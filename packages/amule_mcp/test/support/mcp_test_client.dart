import 'dart:async';

import 'package:dart_mcp/client.dart';
import 'package:dart_mcp/stdio.dart';

/// The two ends of an in-memory stdio connection: JSON lines as on the real
/// wire, without a process.
typedef StdioPair = ({
  Stream<List<int>> serverInput,
  StreamSink<List<int>> serverOutput,
  Stream<List<int>> clientInput,
  StreamSink<List<int>> clientOutput,
});

StdioPair stdioPair() {
  final toServer = StreamController<List<int>>();
  final toClient = StreamController<List<int>>();
  return (
    serverInput: toServer.stream,
    serverOutput: toClient.sink,
    clientInput: toClient.stream,
    clientOutput: toServer.sink,
  );
}

/// An MCP client connected and initialized on [input]/[output], with the
/// server's answer to the initialization.
Future<(ServerConnection, InitializeResult)> connectTestClient({
  required Stream<List<int>> input,
  required StreamSink<List<int>> output,
}) async {
  final client = MCPClient(Implementation(name: 'test-client', version: '0'));
  final connection = client.connectServer(
    stdioChannel(input: input, output: output),
  );
  final initialized = await connection.initialize(
    InitializeRequest(
      protocolVersion: ProtocolVersion.latestSupported,
      capabilities: client.capabilities,
      clientInfo: client.implementation,
    ),
  );
  connection.notifyInitialized();
  return (connection, initialized);
}
