import 'package:material_ui/material_ui.dart';
import 'package:url_launcher/url_launcher.dart';

import '../theme.dart';

/// Page publiée depuis public/confidentialite.html (Firebase Hosting).
const privacyUrl = 'https://bounty-trail.web.app/confidentialite.html';

/// Lien vers la politique de confidentialité (exigé dans l'appli par Google Play).
class PrivacyLink extends StatelessWidget {
  const PrivacyLink({super.key});

  Future<void> _open(BuildContext context) async {
    final messenger = ScaffoldMessenger.of(context);
    var opened = false;
    try {
      opened = await launchUrl(Uri.parse(privacyUrl), mode: LaunchMode.externalApplication);
    } catch (_) {}
    if (!opened) messenger.showSnackBar(const SnackBar(content: Text(privacyUrl)));
  }

  @override
  Widget build(BuildContext context) {
    return TextButton(
      onPressed: () => _open(context),
      style: TextButton.styleFrom(foregroundColor: AppColors.muted),
      child: const Text('Politique de confidentialité'),
    );
  }
}
