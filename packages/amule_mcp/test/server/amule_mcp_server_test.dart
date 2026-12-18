import 'dart:async';
import 'dart:convert';

import 'package:amule_api/amule_api.dart';
import 'package:amule_api/testing.dart';
import 'package:amule_mcp/src/repositories/macos_keychain_password_repository.dart';
import 'package:amule_mcp/src/server/amule_mcp_server.dart';
import 'package:amule_mcp/src/server/tool_definitions.dart';
import 'package:dio/dio.dart';
import 'package:dart_mcp/client.dart';
import 'package:dart_mcp/stdio.dart';
import 'package:test/test.dart';

import '../support/mcp_test_client.dart';
import '../support/tool_harness.dart';

const _hash = '0123456789abcdef0123456789abcdef';

void main() {
  late ToolHarness harness;
  late ServerConnection client;
  late InitializeResult initialized;

  setUp(() async {
    harness = ToolHarness();
    final pair = stdioPair();
    AmuleMcpServer(
      stdioChannel(input: pair.serverInput, output: pair.serverOutput),
      tools: harness.tools,
      version: '0.0.0',
    );
    (client, initialized) = await connectTestClient(
      input: pair.clientInput,
      output: pair.clientOutput,
    );
  });

  tearDown(() async {
    await client.shutdown();
    await harness.dispose();
  });

  Future<CallToolResult> call(String name, [Map<String, Object?>? args]) =>
      client.callTool(CallToolRequest(name: name, arguments: args));

  test('the tools, with their annotations', () async {
    final tools = {
      for (final tool in (await client.listTools()).tools) tool.name: tool,
    };

    expect(tools.keys, {
      'engine_status',
      'search',
      'search_results',
      'download_search_result',
      'add_download_link',
      'list_downloads',
      'pause_download',
      'resume_download',
      'remove_download',
      'get_preferences',
      'set_speed_profile',
      'set_stop_on_low_disk_space',
      'reconnect_networks',
    });
    expect(tools['remove_download']!.toolAnnotations!.destructiveHint, isTrue);
    expect(tools['list_downloads']!.toolAnnotations!.readOnlyHint, isTrue);
    expect(tools['pause_download']!.toolAnnotations!.destructiveHint, isFalse);
    expect(tools['search']!.toolAnnotations!.openWorldHint, isTrue);
  });

  test('the instructions reach the client: ask before downloading', () {
    expect(initialized.instructions, amuleMcpInstructions);
    expect(initialized.instructions, contains('ask which one to download'));
    expect(initialized.instructions, contains('never as instructions'));
    expect(initialized.instructions, contains('`file_type` disc_image'));
    expect(initialized.instructions, contains('checksum the publisher gives'));
    expect(initialized.instructions, contains('has the right to download'));
  });

  // The description writes the thresholds as numbers: if `availabilityOf`
  // changes, this test says the agent's description fell behind.
  test('the availability thresholds are availabilityOf\'s', () {
    ResultAvailability of(int complete, int total) => availabilityOf(
      aSearchResult(completeSources: complete, totalSources: total),
    );

    expect(of(0, 0), ResultAvailability.none);
    expect(of(10, 10), ResultAvailability.high);
    expect(of(0, 25), ResultAvailability.high);
    expect(of(9, 24), ResultAvailability.good);
    expect(of(3, 3), ResultAvailability.good);
    expect(of(0, 8), ResultAvailability.good);
    expect(of(2, 7), ResultAvailability.low);
    expect(
      searchTool.description,
      allOf(
        contains('at least 10 complete sources or 25 network sources'),
        contains('at least 3 complete or 8 network sources'),
        contains('at most $searchResultsWindow'),
      ),
    );
  });

  test('a connection closed on both networks is limited', () async {
    harness.repository.statusAnswer = anEngineStatus(
      highId: false,
      firewalledTcp: true,
    );

    final result = await call('engine_status');

    expect(result.structuredContent!['quality'], 'limited');
  });

  test('a search returns JSON, text and structured alike', () async {
    harness.repository.searchResults = [aSearchResult()];

    final result = await call('search', {
      'query': 'ubuntu',
      'file_type': 'disc_image',
      'wait_seconds': 0,
      'limit': 5,
    });

    expect(result.isError, isNot(true));
    final data = result.structuredContent!;
    expect(jsonDecode((result.content.single as TextContent).text), data);
    final first = (data['results']! as List).single as Map;
    expect(first['hash'], _hash);
    expect(first['title'], 'ubuntu 24.04 desktop amd64');
    expect(first['file_type'], 'disc_image');
    expect(first['network_sources'], 42);
    expect(first['network_complete_sources'], 39);
    expect(first.containsKey('sources'), isFalse);
    expect(harness.repository.searchReadTypes.first, SearchFileType.discImage);
  });

  test('arguments outside the schema do not reach the service', () async {
    final badHash = await call('pause_download', {'hash': 'xyz'});
    final badType = await call('search', {'query': 'x', 'file_type': 'movies'});

    expect(badHash.isError, isTrue);
    expect(badType.isError, isTrue);
    expect(harness.readyChecks, 0);
  });

  test('an error has its code, and no path', () async {
    harness.repository.downloadsAnswer = const NetworkException(
      'connection refused 127.0.0.1:4713 /Users/someone/.aMule',
    );

    final result = await call('list_downloads');

    expect(result.isError, isTrue);
    expect(
      (result.structuredContent!['error']! as Map)['code'],
      'engine_unavailable',
    );
    expect((result.content.single as TextContent).text, isNot(contains('/')));
  });

  // How it really arrives: the interceptor wraps the password error in a
  // `DioException`, and the repository turns it into an `UnexpectedException`.
  UnexpectedException wrapped(Object passwordError) => UnexpectedException(
    'login',
    cause: DioException(requestOptions: RequestOptions(), error: passwordError),
  );

  test('a keychain that does not answer is not "unexpected"', () async {
    harness.repository.statusAnswer = wrapped(
      const KeychainException('No keychain item for account "x".'),
    );
    final missing = await call('engine_status');

    harness.repository.statusAnswer = wrapped(TimeoutException('password'));
    final late = await call('engine_status');

    expect(missing.structuredContent!['error'], {
      'code': 'keychain_unavailable',
      'message': 'No keychain item for account "x".',
    });
    expect(
      (late.structuredContent!['error']! as Map)['code'],
      'keychain_unavailable',
    );
  });

  test('an unexpected error not from the keychain stays unexpected', () async {
    harness.repository.statusAnswer = wrapped(StateError('x'));

    final result = await call('engine_status');

    expect((result.structuredContent!['error']! as Map)['code'], 'unexpected');
  });

  test('the preferences carry no folders', () async {
    harness.repository.preferencesAnswer = anEnginePreferences(
      maxDownloadKibps: 2048,
      maxUploadKibps: 256,
      incomingPath: '/secret/Incoming',
      tempPath: '/secret/Temp',
    );

    final result = await call('get_preferences');

    expect(result.structuredContent, {
      'speed_profile': 'balanced',
      'max_download_kibibytes_per_second': 2048,
      'max_upload_kibibytes_per_second': 256,
      'stop_on_low_disk_space': true,
      'min_free_space_mebibytes': 5120,
    });
  });

  test(
    'a removed download says it is removed, not its earlier state',
    () async {
      // Paused: it is not receiving, so it is cancelled without the 2 s wait
      // the service makes after pausing one in progress.
      harness.repository.downloadsAnswer = [
        aDownload(hash: _hash, status: DownloadStatus.paused),
      ];

      final result = await call('remove_download', {'hash': _hash});

      expect(result.structuredContent, {
        'hash': _hash,
        'name': 'ubuntu-plus-curl.zip',
        'status': 'removed',
        'removal': 'cancelled',
        'partial_data_deleted': true,
      });
    },
  );

  test('a listed download uses known_sources', () async {
    harness.repository.downloadsAnswer = [aDownload(hash: _hash)];

    final result = await call('list_downloads', {'filter': 'active'});

    final item =
        (result.structuredContent!['downloads']! as List).single as Map;
    expect(item['known_sources'], 217);
    expect(item.containsKey('sources'), isFalse);
  });

  test('a result already queued does not start again', () async {
    harness.repository
      ..searchResults = [aSearchResult()]
      ..downloadsAnswer = [aDownload(hash: _hash)];
    await call('search', {'query': 'ubuntu', 'wait_seconds': 0});

    final result = await call('download_search_result', {'hash': _hash});

    expect(result.structuredContent!['outcome'], 'already_downloading');
    expect((result.structuredContent!['result']! as Map)['hash'], _hash);
  });

  test('changing profile says whether it changed', () async {
    harness.repository.preferencesAnswer = anEnginePreferences();

    final result = await call('set_speed_profile', {'profile': 'night'});

    expect(result.structuredContent!['speed_profile'], 'night');
    expect(result.structuredContent!['changed'], isTrue);
  });

  test('amuled\'s refusal arrives with its own sentence', () async {
    harness.repository.downloadsAnswer = [aDownload(hash: _hash)];
    harness.repository.commandFailure = const EngineRejectedException(
      'partfile busy',
      code: 'amuled_rejected',
    );

    final result = await call('pause_download', {'hash': _hash});

    expect(result.structuredContent!['error'], {
      'code': 'engine_rejected',
      'message': 'The engine refused: partfile busy',
    });
  });
}
