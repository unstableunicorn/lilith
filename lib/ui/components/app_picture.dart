// A square picture from the app's own files, with the card's rounded
// corners. Decoration only: screen readers skip it.

import 'package:lilith/ui/theme/lilith_theme.dart';
import 'package:material_ui/material_ui.dart';

class AppPicture extends StatelessWidget {
  const AppPicture(this.asset, {this.size = 160, super.key});

  /// The asset's path, as listed in pubspec.yaml.
  final String asset;

  /// The side, in logical pixels.
  final double size;

  @override
  Widget build(BuildContext context) => Center(
    child: ClipRRect(
      borderRadius: BorderRadius.circular(Radii.card),
      child: Image.asset(
        asset,
        width: size,
        height: size,
        excludeFromSemantics: true,
      ),
    ),
  );
}
