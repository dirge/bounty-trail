import 'package:material_ui/material_ui.dart';

import '../profile.dart';
import '../theme.dart';

/// Choix de la couleur et de l'avatar (le pseudo a son propre champ sur l'accueil).
class ProfileEditor extends StatelessWidget {
  const ProfileEditor({super.key, required this.color, required this.avatar, required this.onColor, required this.onAvatar});

  final int color;
  final int avatar;
  final ValueChanged<int> onColor;
  final ValueChanged<int> onAvatar;

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        const Text('Ta couleur', style: TextStyle(color: AppColors.muted)),
        const SizedBox(height: 8),
        Wrap(
          spacing: 12,
          runSpacing: 12,
          children: [
            for (var i = 0; i < profileColorCount; i++)
              _Choice(
                key: ValueKey('color-$i'),
                label: 'Couleur ${i + 1}',
                selected: i == color,
                onTap: () => onColor(i),
                child: CircleAvatar(radius: 18, backgroundColor: profileColors[i]),
              ),
          ],
        ),
        const SizedBox(height: 16),
        const Text('Ton avatar', style: TextStyle(color: AppColors.muted)),
        const SizedBox(height: 8),
        Wrap(
          spacing: 12,
          runSpacing: 12,
          children: [
            for (var i = 0; i < avatarCount; i++)
              _Choice(
                key: ValueKey('avatar-$i'),
                label: 'Avatar ${i + 1}',
                selected: i == avatar,
                onTap: () => onAvatar(i),
                child: CircleAvatar(
                  radius: 18,
                  backgroundColor: AppColors.surface,
                  child: Icon(avatarIcons[i], size: 20, color: AppColors.ink),
                ),
              ),
          ],
        ),
        const SizedBox(height: 16),
        Row(
          children: [
            PlayerAvatar(color: color, avatar: avatar, radius: 26),
            const SizedBox(width: 12),
            const Text('Aperçu', style: TextStyle(color: AppColors.muted)),
          ],
        ),
      ],
    );
  }
}

/// Une pastille choisissable, entourée quand elle est sélectionnée.
class _Choice extends StatelessWidget {
  const _Choice({super.key, required this.label, required this.selected, required this.onTap, required this.child});

  final String label;
  final bool selected;
  final VoidCallback onTap;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    return Semantics(
      label: label,
      button: true,
      selected: selected,
      child: InkResponse(
        onTap: onTap,
        radius: 26,
        child: Container(
          padding: const EdgeInsets.all(3),
          decoration: BoxDecoration(
            shape: BoxShape.circle,
            border: Border.all(color: selected ? AppColors.ink : Colors.transparent, width: 2),
          ),
          child: child,
        ),
      ),
    );
  }
}
