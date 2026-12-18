import 'package:material_ui/material_ui.dart';
import 'package:mulo_shared/theme/app_tokens.dart';

import '../../../l10n/l10n.dart';

/// The product name as the brand draws it (docs/design/brand/
/// naming_reference.png, option 1): «Mulo» in the given style, and the final
/// dot in the accent cyan.
///
/// The dot is part of the name, not punctuation: so the whole name is read
/// from `brandName` and only the last character is coloured, and the
/// semantics say the name as it is written.
class BrandWordmark extends StatelessWidget {
  const BrandWordmark({required this.style, super.key});

  final TextStyle? style;

  @override
  Widget build(BuildContext context) {
    final name = context.l10n.brandName;
    final word = name.substring(0, name.length - 1);
    final dot = name.substring(name.length - 1);
    return Text.rich(
      TextSpan(
        children: [
          TextSpan(text: word),
          TextSpan(
            text: dot,
            // The brand mockup uses #38BDF8, which is not among the tokens:
            // it is the closest cyan.
            style: const TextStyle(color: AppTokens.accentBright),
          ),
        ],
      ),
      style: style,
      semanticsLabel: name,
    );
  }
}
