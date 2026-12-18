import 'package:logger/logger.dart';

/// A logger that collects instead of printing.
///
/// The printer is `logger`'s simple one, without colours: the host app's
/// printer belongs to the app, and here only what the services write matters,
/// not how.
class LogCapture implements LogOutput {
  final List<String> lines = [];

  late final Logger logger = Logger(
    // No `DevelopmentFilter`: it depends on `assert`, and a test must not pass
    // or fail depending on how it is compiled.
    filter: ProductionFilter(),
    printer: SimplePrinter(colors: false),
    output: this,
  );

  @override
  void output(OutputEvent event) => lines.addAll(event.lines);

  @override
  Future<void> init() async {}

  @override
  Future<void> destroy() async {}

  /// The whole log as one text, handy to search in.
  String get text => lines.join('\n');
}
