/// An MCP server over stdio for `amuleapi`: an agent searches, downloads and
/// manages the downloads of a running aMule engine.
///
/// The executable is `bin/amule_mcp.dart`; this library exports the
/// configuration and [runAmuleMcp], for whoever wants to embed it.
library;

export 'src/amule_mcp.dart' show runAmuleMcp;
export 'src/config/amule_mcp_config.dart'
    show
        AmuleMcpCommand,
        AmuleMcpConfig,
        AmuleMcpHelp,
        AmuleMcpRun,
        apiPasswordVariable,
        parseAmuleMcpArguments;
