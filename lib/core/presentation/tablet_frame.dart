import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';

/// Largeur maximale de l'application sur grand écran : celle d'une tablette
/// en portrait. Au-delà, l'app est centrée dans une colonne de cette largeur
/// au lieu d'être étirée sur tout l'écran.
const double kTabletFrameMaxWidth = 820;

/// Sur le web (desktop), affiche l'application dans une colonne centrée de
/// la taille d'une tablette. Sur mobile/tablette, ou si la fenêtre est déjà
/// plus étroite que [maxWidth], l'enfant est rendu tel quel.
///
/// Placé dans `MaterialApp.builder`, il enveloppe le Navigator : les écrans,
/// les dialogs et les bottom sheets restent donc tous dans la colonne. Le
/// [MediaQuery] est réécrit pour que les widgets qui lisent la taille écran
/// (`MediaQuery.sizeOf`) voient la largeur de la colonne, pas celle du
/// navigateur.
class TabletFrame extends StatelessWidget {
  const TabletFrame({
    super.key,
    required this.child,
    this.maxWidth = kTabletFrameMaxWidth,
    this.enabled = kIsWeb,
  });

  final Widget child;
  final double maxWidth;
  final bool enabled;

  @override
  Widget build(BuildContext context) {
    final mediaQuery = MediaQuery.of(context);
    if (!enabled || mediaQuery.size.width <= maxWidth) return child;

    final colorScheme = Theme.of(context).colorScheme;
    final isDark = Theme.of(context).brightness == Brightness.dark;

    return ColoredBox(
      color: isDark
          ? Color.lerp(colorScheme.surface, Colors.black, 0.35)!
          : const Color(0xFFE9EBF2),
      child: Center(
        child: DecoratedBox(
          decoration: BoxDecoration(
            boxShadow: [
              BoxShadow(
                color: Colors.black.withValues(alpha: isDark ? 0.5 : 0.12),
                blurRadius: 32,
              ),
            ],
          ),
          child: SizedBox(
            width: maxWidth,
            child: MediaQuery(
              data: mediaQuery.copyWith(
                size: Size(maxWidth, mediaQuery.size.height),
              ),
              child: ClipRect(child: child),
            ),
          ),
        ),
      ),
    );
  }
}
