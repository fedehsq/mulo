// Starts the engine with `AmuleEngine.start` and shows its state: the
// lifecycle phase (from the gateway) and the eD2k and Kad networks (from the
// SSE stream).
import 'dart:ui';

import 'package:amule_api/amule_api.dart';
import 'package:amule_engine/amule_engine.dart';
import 'package:dio/dio.dart';
import 'package:material_ui/material_ui.dart';

const engineConfig = AmuleEngineConfig(
  // The name the port mappings show up under in the router.
  portMappingDescription: 'amule_engine example',
  // The engine's data folder on the desktop.
  desktopConfigDirName: 'amule_engine_example',
  // The secrets' keychain key: never change it afterwards.
  secretsKey: 'amule_engine_example.engine_secrets',
  // Android: Download/amule_engine_example; macOS: ~/Downloads/amule_engine_example.
  export: AmuleExportConfig(folderName: 'amule_engine_example'),
);

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  final dio = Dio(BaseOptions(baseUrl: engineConfig.apiOrigin));
  final engine = await AmuleEngine.start(config: engineConfig, httpClient: dio);
  // `onHide`/`onShow` and not `onPause`/`onResume`: Flutter goes through
  // `paused` only on iOS and Android, and on the desktop `resumed` arrives at
  // every change of the foreground window. `hidden` exists everywhere, once
  // per transition.
  AppLifecycleListener(
    onShow: engine.onAppResumed,
    onHide: engine.onAppPaused,
    onExitRequested: () async {
      // Stops the desktop daemon; on Android and iOS it does nothing.
      await engine.shutdown();
      return AppExitResponse.exit;
    },
  );
  runApp(
    MaterialApp(
      title: 'amule_engine',
      home: EngineStatusPage(engine: engine),
    ),
  );
}

class EngineStatusPage extends StatefulWidget {
  const EngineStatusPage({super.key, required this.engine});

  final AmuleEngine engine;

  @override
  State<EngineStatusPage> createState() => _EngineStatusPageState();
}

class _EngineStatusPageState extends State<EngineStatusPage> {
  // `ObservableValue` is pure Dart, not a Flutter `Listenable`: it is listened
  // to by hand.
  ObservableValue<SyncedValue<EngineStatus>> get _status =>
      widget.engine.sync.status;

  void _onStatus() => setState(() {});

  @override
  void initState() {
    super.initState();
    _status.addListener(_onStatus);
  }

  @override
  void dispose() {
    _status.removeListener(_onStatus);
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final status = switch (_status.value) {
      SyncedLoading() => 'connecting to amuleapi…',
      SyncedFailure(:final error) => 'amuleapi unreachable: $error',
      SyncedData(:final value) =>
        'EC connected: ${value.ecConnected}\n'
            'eD2k: ${value.ed2k.state.name}\nKad: ${value.kad.state.name}\n'
            'down ${value.downloadSpeedBytesPerSecond} B/s, '
            'up ${value.uploadSpeedBytesPerSecond} B/s',
    };
    return Scaffold(
      appBar: AppBar(title: const Text('amule_engine')),
      body: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            ValueListenableBuilder(
              valueListenable: widget.engine.gateway.lifecycle,
              builder: (context, lifecycle, _) => Text(
                'Engine: ${lifecycle.phase.name}'
                '${lifecycle.failure == null ? '' : ' (${lifecycle.failure!.name})'}',
                style: Theme.of(context).textTheme.titleMedium,
              ),
            ),
            const SizedBox(height: 16),
            Text(status),
            const SizedBox(height: 16),
            // «Stop» does not end the engine on iOS: it takes it off the
            // networks and pauses its downloads, and «Start» undoes that.
            Row(
              children: [
                FilledButton(
                  onPressed: widget.engine.gateway.startEngine,
                  child: const Text('Start'),
                ),
                const SizedBox(width: 8),
                OutlinedButton(
                  onPressed: widget.engine.gateway.stopEngine,
                  child: const Text('Stop'),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}
