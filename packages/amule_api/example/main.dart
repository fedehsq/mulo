// A command-line client against an amuleapi that is already running:
//
//   dart run example/main.dart http://127.0.0.1:4713 <password> [query]
//
// Reads the engine's status and, given a query, searches for ten seconds and
// prints the results.
import 'dart:io';

import 'package:amule_api/amule_api.dart';
import 'package:dio/dio.dart';

Future<void> main(List<String> args) async {
  if (args.length < 2) {
    stderr.writeln('usage: main.dart <base url> <password> [query]');
    exitCode = 2;
    return;
  }
  final [baseUrl, password, ...rest] = args;

  // The bare origin: the client's paths already carry `/api/v1`.
  final dio = Dio(BaseOptions(baseUrl: baseUrl));
  dio.interceptors.add(
    AmuleAuthInterceptor(dio: dio, passwordProvider: () async => password),
  );
  final repository = AmuleRepository(apiClient: AmuleApiClient(dio), dio: dio);

  try {
    final status = await repository.fetchStatus();
    stdout.writeln(
      'eD2k: ${status.ed2k.state.name}, Kad: ${status.kad.state.name}, '
      'down ${status.downloadSpeedBytesPerSecond} B/s',
    );

    if (rest.isEmpty) return;
    final searchId = await repository.startSearch(query: rest.join(' '));
    await Future<void>.delayed(const Duration(seconds: 10));
    final session = await repository.fetchSearchResults(searchId);
    for (final result in session.results) {
      stdout.writeln(
        '${result.name}  ${result.sizeBytes} B  '
        '${result.totalSources} sources',
      );
    }
    await repository.closeSearch(searchId);
  } on AmuleException catch (error) {
    stderr.writeln('amuleapi: ${error.runtimeType}: ${error.message}');
    exitCode = 1;
  } finally {
    dio.close();
  }
}
