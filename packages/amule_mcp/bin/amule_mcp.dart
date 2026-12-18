// The MCP server over stdio. stdout is the protocol: nothing is written to
// stdout here, and the log, only with --verbose, goes to stderr (a guard test
// holds it).
import 'dart:io';

import 'package:amule_api/amule_api.dart';
import 'package:amule_mcp/amule_mcp.dart';
import 'package:logger/logger.dart';

Future<void> main(List<String> arguments) async {
  final AmuleMcpCommand command;
  try {
    command = parseAmuleMcpArguments(
      arguments,
      environment: Platform.environment,
    );
  } on FormatException catch (error) {
    stderr.writeln('amule_mcp: ${error.message}');
    exit(64);
  }
  switch (command) {
    case AmuleMcpHelp(:final usage):
      stderr.writeln(usage);
      exit(0);
    case AmuleMcpRun(:final config):
      try {
        await runAmuleMcp(
          config,
          input: stdin,
          output: stdout,
          logger: config.verbose ? _stderrLogger() : silentLogger(),
        );
      } on FormatException catch (error) {
        stderr.writeln('amule_mcp: ${error.message}');
        exit(64);
      }
      // The services' waits (a download just requested, a search's deadline)
      // must not keep alive a process whose client is gone.
      exit(0);
  }
}

// Asked for by the person with --verbose: events, not traffic (no
// interceptor logs the requests). `ProductionFilter` and not
// `DevelopmentFilter`: the compiled executable runs without asserts, and with
// that one the requested log would never arrive.
Logger _stderrLogger() => Logger(
  filter: ProductionFilter(),
  level: Level.debug,
  printer: SimplePrinter(colors: false),
  output: _StderrOutput(),
);

class _StderrOutput extends LogOutput {
  @override
  void output(OutputEvent event) => event.lines.forEach(stderr.writeln);
}
