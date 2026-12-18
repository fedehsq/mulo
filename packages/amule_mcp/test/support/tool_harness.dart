import 'package:amule_api/amule_api.dart';
import 'package:amule_api/testing.dart';
import 'package:amule_mcp/src/services/engine_tool_service.dart';

/// The tool service with `amule_api`'s real services over the fake
/// repository: the collaborator is faked, not the layer.
class ToolHarness {
  ToolHarness({FakeEngineRepository? repository})
    : repository = repository ?? FakeEngineRepository() {
    search = SearchService(repository: this.repository);
    // Two copies, as in the server's composition root.
    sync = EngineSyncService(
      repository: this.repository,
      refreshSearch: search.refresh,
      diskCopiesPerDownload: 2,
    );
    tools = EngineToolService(
      repository: this.repository,
      sync: sync,
      search: search,
      ensureReady: () async {
        readyChecks += 1;
        final failure = readinessFailure;
        if (failure != null) throw failure;
      },
      renewCredentials: () {
        renewals += 1;
        onRenew?.call();
      },
    );
  }

  final FakeEngineRepository repository;
  late final SearchService search;
  late final EngineSyncService sync;
  late final EngineToolService tools;

  int readyChecks = 0;
  int renewals = 0;
  Object? readinessFailure;
  void Function()? onRenew;

  Future<void> dispose() async {
    search.dispose();
    await sync.dispose();
  }
}
