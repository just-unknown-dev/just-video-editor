import 'package:material_ui/material_ui.dart';

import '../app/theme.dart';

/// A small "Beta" pill beside the name of a feature that is still new.
class BetaTag extends StatelessWidget {
  const BetaTag({super.key});

  @override
  Widget build(BuildContext context) => Container(
    padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 1),
    decoration: BoxDecoration(color: Palette.accentSoft, borderRadius: BorderRadius.circular(6)),
    child: Text(
      'Beta',
      style: TextStyle(fontSize: 10, height: 1.4, fontWeight: FontWeight.w600, color: Palette.accentText),
    ),
  );
}

/// [child] (an icon) with a "Beta" pill on its top-right corner, for
/// buttons that have no room for a [BetaTag] beside their label.
class BetaBadge extends StatelessWidget {
  const BetaBadge({super.key, required this.child});

  final Widget child;

  @override
  Widget build(BuildContext context) => Stack(
    clipBehavior: Clip.none,
    children: [
      child,
      Positioned(
        top: -7,
        right: -16,
        child: IgnorePointer(
          child: Container(
            padding: const EdgeInsets.symmetric(horizontal: 4),
            decoration: BoxDecoration(
              color: Palette.accent,
              borderRadius: BorderRadius.circular(5),
              border: Border.all(color: Palette.surface, width: 1.5),
            ),
            child: Text(
              'Beta',
              style: TextStyle(fontSize: 9, height: 1.35, fontWeight: FontWeight.w700, color: Palette.onAccent),
            ),
          ),
        ),
      ),
    ],
  );
}
