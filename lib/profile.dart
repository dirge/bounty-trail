import 'package:material_ui/material_ui.dart';

import 'theme.dart';

/// Profil d'un joueur : nom et photo du compte Google.
/// Il est gardé dans Firestore (`users/{uid}`), puis copié dans la fiche du joueur quand il
/// rejoint une partie. La couleur affichée suit l'ordre d'arrivée dans la salle d'attente ; le
/// champ `color` reste écrit (`firestore.rules` l'exige). Couleur et avatar sont des index :
/// ne jamais réordonner ni retirer d'entrée, seulement en ajouter (et alors relever
/// `profileColorCount` / `avatarCount` ici ET dans `firestore.rules`). L'avatar ne se choisit
/// plus : son icône ne sert que si la photo manque.
class PlayerProfile {
  const PlayerProfile({required this.name, this.color = 0, this.avatar = 0, this.photo});

  final String name;
  final int color;
  final int avatar;
  final String? photo; // adresse de la photo Google

  static const maxNameLength = 20;

  /// Nom Google ramené à la longueur d'un pseudo.
  static String shortName(String? name) {
    final short = String.fromCharCodes((name ?? '').trim().runes.take(maxNameLength)).trim();
    return short.isEmpty ? 'Joueur' : short;
  }

  /// Lit un document Firestore ; un index absent ou hors bornes retombe sur 0
  /// (anciennes fiches de joueur créées avant les profils).
  factory PlayerProfile.fromMap(Map<String, dynamic> d) => PlayerProfile(
        name: (d['name'] as String?) ?? '',
        color: _index(d['color'], profileColorCount),
        avatar: _index(d['avatar'], avatarCount),
        photo: d['photo'] as String?,
      );

  Map<String, dynamic> toMap() => {'name': name, 'color': color, 'avatar': avatar, 'photo': ?photo};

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

/// Pastille ronde : la photo du joueur (à défaut son icône), cerclée de sa couleur.
class PlayerAvatar extends StatelessWidget {
  const PlayerAvatar({super.key, this.color, required this.avatar, this.photo, this.radius = 20});

  final int? color; // null hors d'une partie : teinte neutre
  final int avatar;
  final String? photo;
  final double radius;

  @override
  Widget build(BuildContext context) {
    final url = photo;
    final ring = color == null ? AppColors.line : profileColors[color! % profileColorCount];
    return CircleAvatar(
      radius: radius,
      backgroundColor: ring,
      child: CircleAvatar(
        radius: radius - 3,
        backgroundColor: ring,
        foregroundImage: url == null ? null : NetworkImage(url),
        // Sans réseau, l'icône reste visible.
        onForegroundImageError: url == null ? null : (_, _) {},
        child: Icon(avatarIcons[avatar % avatarCount], size: radius, color: AppColors.background),
      ),
    );
  }
}
