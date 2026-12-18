import 'package:amule_api/models.dart';
import 'package:dart_mcp/server.dart';

// The descriptions are in English: the agent reads them, like the
// `instructions`.

final StringSchema _hash = Schema.string(
  description: 'The ed2k hash: 32 hexadecimal digits.',
  pattern: r'^[0-9a-fA-F]{32}$',
);

/// The wire names of `file_type`, in the order they are shown.
const List<String> fileTypeNames = [
  'any',
  'video',
  'audio',
  'archive',
  'document',
  'picture',
  'disc_image',
  'program',
];

// The limits are read from `speedLimitsOf`: written here as numbers, a
// profile changed in the package would leave the agent a false description.
String _limits(SpeedProfilePreset preset) {
  final limits = speedLimitsOf(preset);
  return '${limits.downKibps} KiB/s down, ${limits.upKibps} up';
}

const List<String> speedProfileNames = ['maximum', 'balanced', 'night'];

// The thresholds are `availabilityOf`'s, written as numbers because the
// package does not expose them: a test compares them with the function.
const String _availabilityHelp =
    '`availability` is how easy the file is to get: none (no sources), high '
    '(at least 10 complete sources or 25 network sources), good (at least 3 '
    'complete or 8 network sources), low (anything else).';

const String _searchResultsHelp =
    'Each result has `network_sources` and `network_complete_sources`: the '
    'sources the network announced for the file (complete = with the whole '
    'file), not peers connected to this engine. $_availabilityHelp '
    '`status` is what the engine knew of the file when the results were '
    'read, as aMule reports it: fresh (not known), queued (in its download '
    'list), downloaded (known to this engine: downloaded or shared here at '
    'some point, possibly deleted since), canceled (a download of it was '
    'cancelled before), queued_canceled (cancelled before and queued '
    'again); list_downloads is fresher. `total_results` counts the results '
    'kept by the anti-fake filter (`results` holds the first `limit`), out '
    'of at most $searchResultsWindow read from the engine (the ones with most '
    'sources): a search can have more. `filtered_suspicious` is how many of '
    'those were hidden by the '
    'filter (Android packages, executables not asked for, double '
    'extensions like .avi.exe, tiny media files, fake codec packs). Passing '
    'it is a heuristic on name and size, not a check of the content.';

const List<String> downloadsFilterNames = ['all', 'active', 'completed'];

final Tool engineStatusTool = Tool(
  name: 'engine_status',
  description:
      'Network status of the aMule engine: eD2k and Kad connection, speeds, '
      'free space for downloads. `quality`: optimal (reachable from outside '
      'on at least one network: eD2k with HighID, or Kad connected and not '
      'firewalled), limited (connected, but eD2k is LowID or down and Kad is '
      'firewalled or down: it works, with fewer sources), connecting, '
      'disconnected. A Kad `firewalled` of null means not known yet, and is '
      'not counted as a problem.',
  inputSchema: Schema.object(),
  annotations: ToolAnnotations(readOnlyHint: true, idempotentHint: true),
);

final Tool searchTool = Tool(
  name: 'search',
  description:
      'Search the eD2k and Kad networks and wait up to wait_seconds for the '
      'results. Starting a search replaces the previous one. Show the person '
      'the best few results and ask which one to download. Only for content '
      'the person has the right to download (see the server instructions). '
      '$_searchResultsHelp',
  inputSchema: Schema.object(
    properties: {
      'query': Schema.string(
        description: 'Words to search for.',
        minLength: 1,
        maxLength: 200,
      ),
      'file_type': EnumSchema.untitledSingleSelect(
        description: 'Kind of file. Default: any.',
        values: fileTypeNames,
      ),
      'wait_seconds': Schema.int(
        description: 'How long to wait for the search to finish. Default: 20.',
        minimum: 0,
        maximum: 90,
      ),
      'limit': Schema.int(
        description: 'How many results to return. Default: 20.',
        minimum: 1,
        maximum: 50,
      ),
    },
    required: ['query'],
  ),
  annotations: ToolAnnotations(destructiveHint: false, openWorldHint: true),
);

final Tool searchResultsTool = Tool(
  name: 'search_results',
  description:
      'The results of the current search, read again: a search goes on '
      'after `search` returns. Same fields as `search`.',
  inputSchema: Schema.object(
    properties: {
      'limit': Schema.int(
        description: 'How many results to return. Default: 20.',
        minimum: 1,
        maximum: 50,
      ),
    },
  ),
  annotations: ToolAnnotations(readOnlyHint: true, openWorldHint: true),
);

final Tool downloadSearchResultTool = Tool(
  name: 'download_search_result',
  description:
      'Download a result of the current search, by its hash. Only after the '
      'person chose it. `outcome`: started, already_downloading (it is in the '
      'download list, not finished, or requested moments ago: nothing added) '
      'or already_downloaded (it is in the list, finished: nothing added). If '
      'the download list cannot be read, this check is skipped and the '
      'download is requested anyway.',
  inputSchema: Schema.object(properties: {'hash': _hash}, required: ['hash']),
  annotations: ToolAnnotations(
    destructiveHint: false,
    openWorldHint: true,
    idempotentHint: true,
  ),
);

final Tool addDownloadLinkTool = Tool(
  name: 'add_download_link',
  description: 'Download from an ed2k:// or magnet: link the person gave.',
  inputSchema: Schema.object(
    properties: {
      'link': Schema.string(
        description: 'An ed2k:// or magnet: link.',
        minLength: 1,
      ),
    },
    required: ['link'],
  ),
  annotations: ToolAnnotations(destructiveHint: false, openWorldHint: true),
);

final Tool listDownloadsTool = Tool(
  name: 'list_downloads',
  description:
      'Downloads in progress and finished. `known_sources` are the peers the '
      'engine knows for that download, `transferring_sources` those sending '
      'data now: not the same as `network_sources` in search results.',
  inputSchema: Schema.object(
    properties: {
      'filter': EnumSchema.untitledSingleSelect(
        description:
            'Which downloads. Default: all. active is everything not '
            'finished, paused, stopped and erroneous ones included.',
        values: downloadsFilterNames,
      ),
    },
  ),
  annotations: ToolAnnotations(readOnlyHint: true, idempotentHint: true),
);

final Tool pauseDownloadTool = Tool(
  name: 'pause_download',
  description: 'Pause a download, by its hash.',
  inputSchema: Schema.object(properties: {'hash': _hash}, required: ['hash']),
  annotations: ToolAnnotations(destructiveHint: false, idempotentHint: true),
);

final Tool resumeDownloadTool = Tool(
  name: 'resume_download',
  description: 'Resume a paused download, by its hash.',
  inputSchema: Schema.object(properties: {'hash': _hash}, required: ['hash']),
  annotations: ToolAnnotations(destructiveHint: false, idempotentHint: true),
);

final Tool removeDownloadTool = Tool(
  name: 'remove_download',
  description:
      'Cancel a download in progress (its partial data is deleted), or clear '
      'a finished one from the list. Ask the person first. A finished file '
      'that is kept and shared can only be removed from the app. Answers '
      '`status` removed, `removal` cancelled or cleared_from_list, and '
      '`partial_data_deleted` (true only for a cancelled download; a cleared '
      'finished file stays on disk). A download that was removed meanwhile '
      'elsewhere is reported as removed too.',
  inputSchema: Schema.object(properties: {'hash': _hash}, required: ['hash']),
  annotations: ToolAnnotations(destructiveHint: true),
);

final Tool getPreferencesTool = Tool(
  name: 'get_preferences',
  description:
      'Speed profile and limits, and whether downloads stop when free space '
      'runs low. A limit of 0 means no limit. `speed_profile` is custom when '
      'the limits match no profile (set elsewhere, e.g. the web interface).',
  inputSchema: Schema.object(),
  annotations: ToolAnnotations(readOnlyHint: true, idempotentHint: true),
);

final Tool setSpeedProfileTool = Tool(
  name: 'set_speed_profile',
  description:
      'Set the bandwidth limits: maximum (no limits), balanced '
      '(${_limits(SpeedProfilePreset.balanced)}) or night '
      '(${_limits(SpeedProfilePreset.night)}). custom cannot be set from '
      'here. Answers the preferences and `changed` (false if the limits '
      'were already these).',
  inputSchema: Schema.object(
    properties: {
      'profile': EnumSchema.untitledSingleSelect(values: speedProfileNames),
    },
    required: ['profile'],
  ),
  annotations: ToolAnnotations(destructiveHint: false, idempotentHint: true),
);

final Tool setStopOnLowDiskSpaceTool = Tool(
  name: 'set_stop_on_low_disk_space',
  description:
      'Whether the engine stops downloading when free space falls below its '
      'threshold. Answers the preferences and `changed` (false if it was '
      'already so).',
  inputSchema: Schema.object(
    properties: {'enabled': Schema.bool()},
    required: ['enabled'],
  ),
  annotations: ToolAnnotations(destructiveHint: false, idempotentHint: true),
);

final Tool reconnectNetworksTool = Tool(
  name: 'reconnect_networks',
  description: 'Reconnect the eD2k and Kad networks that are down.',
  inputSchema: Schema.object(),
  annotations: ToolAnnotations(destructiveHint: false, openWorldHint: true),
);
