import 'package:logger/logger.dart';

/// The application's logger: one yellow line per event, debug only.
///
/// **Debug only, and that is not a style preference.** Request and response
/// bodies pass through here, and in almost every application part of what
/// they hold is personal: in release they would end up in `logcat`, which on
/// Android anyone with a cable and `adb` can read. [DevelopmentFilter] turns
/// everything off when `assert`s are disabled, i.e. in profile and release.
///
/// The decision is taken once, here, and a guard test pins it. Left to each
/// call site, it would be taken every time by whoever is adding a log at that
/// moment.
///
/// Whoever wants diagnostics in production must not remove this filter: send
/// **events**, not traffic — "list loaded", not the list.
Logger buildAppLogger() =>
    Logger(filter: DevelopmentFilter(), printer: YellowPrinter());

/// A single yellow line, with the time.
///
/// No frames or stack traces by default: this logger tells traffic and
/// states, and twenty HTTP requests in twenty ASCII boxes cannot be read.
class YellowPrinter extends LogPrinter {
  YellowPrinter();

  /// 220 and not pure yellow (226): on VS Code's light theme 226 is almost
  /// invisible, this one reads on both.
  static const AnsiColor _yellow = AnsiColor.fg(220);

  @override
  List<String> log(LogEvent event) {
    final time = event.time;
    final stamp =
        '${_two(time.hour)}:${_two(time.minute)}:${_two(time.second)}'
        '.${time.millisecond.toString().padLeft(3, '0')}';

    return [
      _yellow('$stamp  ${event.message}'),
      if (event.error != null) _yellow('$stamp  ↳ ${event.error}'),
    ];
  }

  static String _two(int value) => value.toString().padLeft(2, '0');
}
