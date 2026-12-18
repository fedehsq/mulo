import 'package:material_ui/material_ui.dart';
import 'package:qr/qr.dart';
import 'package:mulo_shared/theme/app_tokens.dart';

import '../../../theme/app_metrics.dart';

// The light margin around the code, in modules: cameras need it to find the
// edges (ISO/IEC 18004 asks for 4 modules).
const int _quietModules = 4;

/// The pairing link's QR, drawn with `qr`: dark modules on a light ground,
/// always, because a camera reads an inverted QR poorly.
class PairingQr extends StatelessWidget {
  const PairingQr({required this.link, super.key});

  final String link;

  @override
  Widget build(BuildContext context) => SizedBox.square(
    dimension: AppMetrics.qrSize,
    child: CustomPaint(painter: _QrPainter(link)),
  );
}

// The code is computed only when painting, and repainted only for a new
// link: the screen rebuilds at every second of the countdown, and the QR
// does not change.
class _QrPainter extends CustomPainter {
  _QrPainter(this._link);

  final String _link;

  late final QrImage _image = QrImage(
    QrCode(
      payload: QrPayload.fromString(_link),
      errorCorrectLevel: QrErrorCorrectLevel.medium,
    ),
  );

  @override
  void paint(Canvas canvas, Size size) {
    canvas.drawRect(Offset.zero & size, Paint()..color = AppTokens.surface);
    final count = _image.moduleCount;
    final module = size.shortestSide / (count + 2 * _quietModules);
    // No antialiasing: two adjacent modules leave no light line between them.
    final dark = Paint()
      ..color = AppTokens.textPrimary
      ..isAntiAlias = false;
    for (var row = 0; row < count; row++) {
      for (var col = 0; col < count; col++) {
        if (!_image.isDark(row, col)) continue;
        canvas.drawRect(
          Rect.fromLTWH(
            (col + _quietModules) * module,
            (row + _quietModules) * module,
            module,
            module,
          ),
          dark,
        );
      }
    }
  }

  @override
  bool shouldRepaint(_QrPainter oldDelegate) => oldDelegate._link != _link;
}
