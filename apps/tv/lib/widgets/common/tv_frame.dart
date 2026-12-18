import 'package:material_ui/material_ui.dart';

import '../../theme/tv_metrics.dart';

/// A TV page's screen: the title at the top and the content, all inside the
/// margin against overscan.
///
/// No `AppBar`: the back arrow is the remote's key, and a bar at the top would
/// take the focus for nothing.
class TvFrame extends StatelessWidget {
  const TvFrame({required this.title, required this.child, super.key});

  final String title;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      body: Padding(
        padding: const EdgeInsets.symmetric(
          horizontal: TvMetrics.safeHorizontal,
          vertical: TvMetrics.safeVertical,
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            // A name that comes from outside (a phone's) is not interpreted:
            // it is shown, on one line.
            Text(
              title,
              style: Theme.of(context).textTheme.headlineMedium,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
            ),
            const SizedBox(height: TvMetrics.spaceLg),
            Expanded(child: child),
          ],
        ),
      ),
    );
  }
}
