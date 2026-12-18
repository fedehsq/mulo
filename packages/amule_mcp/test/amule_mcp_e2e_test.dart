@Timeout(Duration(minutes: 2))
library;

import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:dart_mcp/client.dart';
import 'package:test/test.dart';

import 'support/fake_amuleapi.dart';
import 'support/mcp_test_client.dart';

/// The server started as an MCP client starts it, with the stdout lines and
/// the stderr text collected.
class _Session {
  _Session(this.process, this.client, this.stdoutLines, this.stderrText);

  final Process process;
  final ServerConnection client;
  final List<String> stdoutLines;
  final StringBuffer stderrText;

  Future<CallToolResult> call(String name, [Map<String, Object?>? args]) =>
      client.callTool(CallToolRequest(name: name, arguments: args));

  Future<void> close() async {
    await client.shutdown();
    await process.exitCode.timeout(
      const Duration(seconds: 10),
      onTimeout: () {
        process.kill();
        return -1;
      },
    );
  }
}

// The real executable: a process, stdin and stdout. `dart bin/...` and not
// `dart run`, which writes its build messages to stdout and would break the
// protocol.
Future<_Session> _start(FakeAmuleApi api, {required String password}) async {
  final process = await Process.start(
    Platform.resolvedExecutable,
    ['bin/amule_mcp.dart', '--api-url', api.origin, '--verbose'],
    environment: {'AMULE_API_PASSWORD': password},
  );
  final stdoutLines = <String>[];
  final stderrText = StringBuffer();
  process.stderr.transform(utf8.decoder).listen(stderrText.write);

  // Every stdout line passes through here before reaching the client: this is
  // how we see whether anything that is not the protocol ends up in it.
  final toClient = StreamController<List<int>>();
  process.stdout.transform(utf8.decoder).transform(const LineSplitter()).listen(
    (line) {
      stdoutLines.add(line);
      toClient.add(utf8.encode('$line\n'));
    },
    onDone: toClient.close,
  );
  final (client, _) = await connectTestClient(
    input: toClient.stream,
    output: process.stdin,
  );
  return _Session(process, client, stdoutLines, stderrText);
}

void main() {
  late FakeAmuleApi api;

  setUp(() async {
    api = await FakeAmuleApi.start(password: 'test-password');
  });

  tearDown(() => api.close());

  test('status, search and downloads against a fake amuleapi', () async {
    final session = await _start(api, password: 'test-password');
    addTearDown(session.close);

    final status = await session.call('engine_status');
    expect(status.isError, isNot(true), reason: '${session.stderrText}');
    expect((status.structuredContent!['ed2k']! as Map)['state'], 'connected');

    final search = await session.call('search', {
      'query': 'ubuntu',
      'wait_seconds': 10,
    });
    expect(search.isError, isNot(true), reason: '${session.stderrText}');
    expect(search.structuredContent!['phase'], 'finished');
    expect(search.structuredContent!['total_results'], 1);

    final downloads = await session.call('list_downloads');
    expect(
      (downloads.structuredContent!['downloads']! as List).single,
      containsPair('hash', '551520eb1d4c2b09462c20ac911b0e9e'),
    );

    // The probe first of all, then the login with the environment's password.
    expect(api.requests.first, 'GET /api/v1/health');
    expect(api.requests, contains('POST /api/v1/auth/login'));

    // stdout is protocol only, even with --verbose: the log is on stderr.
    expect(session.stderrText.toString(), contains('MCP server started'));
    expect(session.stdoutLines, isNotEmpty);
    for (final line in session.stdoutLines) {
      expect(
        jsonDecode(line),
        containsPair('jsonrpc', '2.0'),
        reason: 'only JSON-RPC on stdout: $line',
      );
    }
  });

  test('wrong password and concurrent calls: two logins per process', () async {
    final session = await _start(api, password: 'wrong');
    addTearDown(session.close);

    final results = await Future.wait([
      for (var i = 0; i < 3; i++) session.call('engine_status'),
    ]);

    for (final result in results) {
      expect(
        (result.structuredContent!['error']! as Map)['code'],
        'password_mismatch',
      );
    }
    // amuleapi's limiter blocks the address after five failed logins in a
    // minute, for the app too: two, the first read and the read again.
    expect(
      api.requests.where((request) => request == 'POST /api/v1/auth/login'),
      hasLength(2),
    );
  });

  test('the space counts the copy the app makes in Downloads', () async {
    // The result weighs 4.8 GB, the queued download still needs 2.7 GB and
    // 10 are free: it would fit once, not twice. It pins the composition
    // root's value, not a test's.
    final roomy = await FakeAmuleApi.start(
      password: 'test-password',
      tempFreeBytes: 10000000000,
    );
    addTearDown(roomy.close);
    final session = await _start(roomy, password: 'test-password');
    addTearDown(session.close);

    final search = await session.call('search', {
      'query': 'ubuntu',
      'wait_seconds': 10,
    });
    expect(search.isError, isNot(true), reason: '${session.stderrText}');
    final download = await session.call('download_search_result', {
      'hash': '0123456789abcdef0123456789abcdef',
    });

    expect(
      (download.structuredContent!['error']! as Map)['code'],
      'insufficient_space',
    );
    expect(roomy.requests, isNot(contains(endsWith('/download'))));
  });

  test('with stdin closed, the process exits', () async {
    final session = await _start(api, password: 'test-password');
    await session.client.shutdown();

    expect(
      await session.process.exitCode.timeout(const Duration(seconds: 10)),
      0,
    );
  });
}
