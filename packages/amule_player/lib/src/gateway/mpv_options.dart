import '../models/preview_format.dart';

/// The `demuxer-lavf-o` options common to every format.
///
/// Setting the property replaces the whole list media_kit 1.2.6 sets on its
/// own (`NativePlayer._create`): `seg_max_retry=5`, `strict=experimental`,
/// `allowed_extensions=ALL` and a `protocol_whitelist` with `file`, `https`,
/// `udp`, `rtp`, `tls`, `data`, `crypto`. Those defaults are made for
/// streaming (HLS), and with a file that came from strangers they are a
/// danger: tried with media_kit's libmpv (mpv 0.36, FFmpeg 6.0), an HLS
/// playlist named `.mkv` made FFmpeg open `file:///etc/hosts`. The preview
/// reads one file, over `http` on `127.0.0.1`: `http` and the `tcp` under it
/// stay, and `allowed_extensions` goes back to FFmpeg's restricted list.
/// `strict=experimental` stays: it is media_kit's, and without it a file that
/// opens today might no longer open.
const _lavfOptions = <String>[
  'strict=experimental',
  'protocol_whitelist=[http,tcp]',
];

/// The codecs mpv decodes in hardware: mpv's default list (`hwdec-codecs`,
/// mpv 0.36.0, the one in media_kit's libmpv on Android and macOS), set by
/// hand because media_kit on Android replaces it with its own
/// (`AndroidVideoController.create`), which adds `mpeg4` and `mpeg2video`.
///
/// MPEG-4 Part 2 (XviD, DivX) in an AVI has packets without a PTS; FFmpeg's
/// MediaCodec decoder passes them with PTS 0, and the one on a Fire TV Stick
/// 4K (OMX.MTK, Fire OS 8, 2026-11-17) returned frames with timestamps going
/// backwards: mpv dropped them as invalid, the picture ran at 2 frames per
/// second and the position stayed at 0. In software the same file plays at
/// 25 fps with no dropped frames, on less than half a core (see
/// `docs/vendor/media_kit.md`). Nothing changes on the desktop: it is already
/// the list mpv uses. `vc1` and `prores`, which media_kit on Android leaves
/// out, fall back to software where MediaCodec lacks them (see
/// [mpvHardwareDecoders]).
const mpvDefaultHardwareDecodedCodecs = 'h264,vc1,hevc,vp8,vp9,av1,prores';

/// The hardware decoders mpv tries, in order: MediaCodec with its frames
/// handed to the GPU, then mpv's `auto`, media_kit's desktop default.
///
/// media_kit on Android sets `auto-safe`, which with `vo=gpu` picks
/// `mediacodec-copy`: every decoded frame copied back to memory by the
/// vendor's codec service and uploaded again. On a TCL Google TV (Realtek
/// rtd288o, Android 11, 2026-12-06) that copy kept `media.codec` at 85% of a
/// core and delivered about 18 frames a second: a 1080p30 H.264 file dropped
/// 7 frames a second and fell behind its audio, a 720p 23.976 fps one dropped
/// 16 of its 24 — a constant judder. `mediacodec` (libmpv's AImageReader
/// interop, zero copy) plays both with no dropped frames, `media.codec` at
/// 11%. A codec outside [mpvDefaultHardwareDecodedCodecs] (XviD) still goes
/// to software, as with `auto-safe`; `vo=mediacodec_embed`, the other
/// zero-copy route, would leave those black. Where MediaCodec does not exist
/// (the desktop) mpv skips it and `auto` is what it had before.
const mpvHardwareDecoders = 'mediacodec,auto';

/// The mpv properties to set before opening a file for preview.
///
/// They are set at every open, not once: `demuxer-lavf-o` changes with the
/// format, and the next preview may be of another type.
Map<String, String> mpvOptionsFor(PreviewFormat format) => {
  // The server holds a read that runs into a missing stretch open until the
  // data arrives, minutes even: with media_kit's 5 s mpv would close the file
  // as if the network had dropped.
  'network-timeout': '600',
  // The demuxer cache: 32 MiB ahead is enough for a preview; less is needed
  // behind, because going back is a reload and does not read from the cache
  // (see `reloadAt`).
  'demuxer-max-bytes': '32MiB',
  'demuxer-max-back-bytes': '8MiB',
  // No reference followed: a file that names others (an HLS playlist, an
  // MKV's ordered chapters, a MOV's `dref` reference) makes nothing open but
  // itself. Without it the whitelist below blocks `file:` and `https:`, but
  // an `http:` to another host would pass — a network request started by the
  // file. Tried on media_kit's libmpv: the hostile playlist opens nothing,
  // and MP4, MKV, WebM, AVI and MP3 open.
  'access-references': 'no',
  'demuxer-lavf-o': [..._lavfOptions, ...?_lavfOptionFor(format)].join(','),
  // See [mpvDefaultHardwareDecodedCodecs].
  'hwdec-codecs': mpvDefaultHardwareDecodedCodecs,
  // See [mpvHardwareDecoders].
  'hwdec': mpvHardwareDecoders,
};

List<String>? _lavfOptionFor(PreviewFormat format) => switch (format) {
  // A "faststart" MP4 with a `free` atom at the end makes lavf read the whole
  // file to the end before starting: on an incomplete file that means
  // stopping at the first gap. Ignoring the index avoids it, and seeking
  // (that is, reloading at a time) still works.
  PreviewFormat.mp4 => ['fflags=+ignidx'],
  // Without the Xing header's table of contents (TOC) a variable-bitrate MP3
  // seeks badly: the requested time and the point read do not match.
  PreviewFormat.mp3 => ['usetoc=1'],
  PreviewFormat.matroska || PreviewFormat.avi || PreviewFormat.other => null,
};

/// The properties to read back after [mpvOptionsFor], for
/// [mpvOptionsApplied].
const mpvGuardedProperties = ['access-references', 'demuxer-lavf-o'];

/// Whether the options that close the player off from the rest of the system
/// are really in effect, from the values read back from mpv after setting
/// them.
///
/// media_kit's `setProperty` does not say whether mpv accepted: a rejected
/// property would leave media_kit's defaults (`allowed_extensions=ALL`, a
/// whitelist with `file`) and the file would open anyway. Better not to open
/// it. The whitelist is read as a list and must be a subset of `http` and
/// `tcp`: looking only for the bad words would let `https`, `crypto` or
/// `data` through. mpv rewrites the list its own way, and the square brackets
/// may disappear: without them, the protocols are the items after
/// `protocol_whitelist=` up to the first one that is another option (it has
/// an `=`). A missing whitelist means every protocol, and that is not
/// acceptable either. `file` as a word appears in none of our options, so
/// finding it anywhere means something still names it.
bool mpvOptionsApplied(Map<String, String> readBack) {
  if (readBack['access-references'] != 'no') return false;
  final lavf = readBack['demuxer-lavf-o'] ?? '';
  final whitelists = _protocolWhitelists(lavf);
  if (whitelists.isEmpty) return false;
  for (final protocols in whitelists) {
    if (protocols.isEmpty || !_allowedProtocols.containsAll(protocols)) {
      return false;
    }
  }
  if (lavf.toLowerCase().contains('allowed_extensions=all')) return false;
  return !RegExp(r'\bfile\b').hasMatch(lavf);
}

const _allowedProtocols = {'http', 'tcp'};

const _whitelistKey = 'protocol_whitelist=';

/// The protocols of every `protocol_whitelist=` in [lavf], with or without
/// square brackets. All of them, not the first: with two, there is no
/// telling which one wins.
List<Set<String>> _protocolWhitelists(String lavf) => [
  for (final match in _whitelistKey.allMatches(lavf))
    _protocolsAfter(lavf.substring(match.end)),
];

Set<String> _protocolsAfter(String rest) {
  final List<String> items;
  if (rest.startsWith('[')) {
    final close = rest.indexOf(']');
    // A bracket never closed is not a list that can be read.
    if (close < 0) return const {};
    items = rest.substring(1, close).split(',');
  } else {
    items = rest.split(',').takeWhile((item) => !item.contains('=')).toList();
  }
  return {
    for (final item in items)
      if (item.trim().isNotEmpty) item.trim().toLowerCase(),
  };
}
