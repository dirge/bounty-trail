import 'package:material_ui/material_ui.dart';

import 'theme.dart';

/// Profil d'un joueur : pseudo, couleur et avatar, choisis une fois et gardés
/// dans Firestore (`users/{uid}`), puis copiés dans la fiche du joueur quand il
/// rejoint une partie. La couleur et l'avatar sont des index dans les listes
/// ci-dessous : ne jamais réordonner ni retirer d'entrée, seulement en ajouter
/// (et alors relever `profileColorCount` / `avatarCount` ici ET dans
/// `firestore.rules`).
class PlayerProfile {
  const PlayerProfile({required this.name, this.color = 0, this.avatar = 0});

  final String name;
  final int color;
  final int avatar;

  static const maxNameLength = 20;

  PlayerProfile copyWith({String? name, int? color, int? avatar}) =>
      PlayerProfile(name: name ?? this.name, color: color ?? this.color, avatar: avatar ?? this.avatar);

  /// Lit un document Firestore ; un index absent ou hors bornes retombe sur 0
  /// (anciennes fiches de joueur créées avant les profils).
  factory PlayerProfile.fromMap(Map<String, dynamic> d) => PlayerProfile(
        name: (d['name'] as String?) ?? '',
        color: _index(d['color'], profileColorCount),
        avatar: _index(d['avatar'], avatarCount),
      );

  Map<String, dynamic> toMap() => {'name': name, 'color': color, 'avatar': avatar};

  static int _index(Object? v, int count) => v is int && v >= 0 && v < count ? v : 0;
}

/// Palette des joueurs. Elle évite l'ambre (chasseur), le bleu clair (fugitif)
/// et le rouge (cercle, danger) pour ne jamais être confondue avec un rôle.
const profileColors = <Color>[
  Color(0xFF6FD38A), // vert
  Color(0xFFB58CFF), // violet
  Color(0xFFFF8FC7), // rose
  Color(0xFFD4E157), // citron
  Color(0xFF2EC4B6), // turquoise
  Color(0xFFE8DCC4), // sable
];

const avatarIcons = <IconData>[
  Icons.pets,
  Icons.bolt,
  Icons.star,
  Icons.anchor,
  Icons.diamond,
  Icons.eco,
  Icons.local_fire_department,
  Icons.rocket_launch,
];

// Doivent rester égaux à `profileColors.length` et `avatarIcons.length`
// (vérifié par test) et aux bornes de firestore.rules.
const profileColorCount = 6;
const avatarCount = 8;

/// Pastille ronde : l'avatar du joueur sur sa couleur.
class PlayerAvatar extends StatelessWidget {
  const PlayerAvatar({super.key, required this.color, required this.avatar, this.radius = 20});

  final int color;
  final int avatar;
  final double radius;

  @override
  Widget build(BuildContext context) {
    return CircleAvatar(
      radius: radius,
      backgroundColor: profileColors[color % profileColorCount],
      child: Icon(avatarIcons[avatar % avatarCount], size: radius * 1.1, color: AppColors.background),
    );
  }
}
