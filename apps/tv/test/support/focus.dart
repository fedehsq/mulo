import 'package:material_ui/material_ui.dart';

/// The first text inside the control that has the focus now: this way a test
/// says where the remote's cursor is with the words read on screen. `null` if
/// the focus is not on a control with a text.
String? focusedText() {
  final context = FocusManager.instance.primaryFocus?.context;
  if (context == null) return null;
  String? found;
  void visit(Element element) {
    if (found != null) return;
    final widget = element.widget;
    if (widget is Text) {
      found = widget.data;
      return;
    }
    element.visitChildren(visit);
  }

  (context as Element).visitChildren(visit);
  return found;
}
