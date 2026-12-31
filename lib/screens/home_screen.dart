import 'package:firebase_core/firebase_core.dart';
import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import '../profile.dart';
import '../services/game_service.dart';
import '../theme.dart';
import '../widgets/privacy_link.dart';
import '../widgets/version_label.dart';
import 'lobby_screen.dart';

class HomeScreen extends StatefulWidget {
  const HomeScreen({super.key, required this.service});

  final GameService service;

  @override
  State<HomeScreen> createState() => _HomeScreenState();
}

class _HomeScreenState extends State<HomeScreen> {
  Account? _account;
  bool _checking = true; // le compte de la dernière fois est en cours de relecture
  final _code = TextEditingController();
  final _huntMin = TextEditingController(text: '$defaultHuntMin');
  final _revealEveryMin = TextEditingController(text: '$defaultRevealEveryMin');
  final _lastRevealEveryMin = TextEditingController(text: '$defaultLastRevealEveryMin');
  final _revealSec = TextEditingController(text: '$defaultRevealSec');
  final _diameter1M = TextEditingController(text: '$defaultDiameter1M');
  final _diameter2M = TextEditingController(text: '$defaultDiameter2M');
  final _diameter3M = TextEditingController(text: '$defaultDiameter3M');
  bool _busy = false;
  String? _error;
  String? _saved; // partie quittée sans la terminer (appli fermée, retour accidentel)

  @override
  void initState() {
    super.initState();
    _restore();
  }

  Future<void> _restore() async {
    Account? account;
    try {
      account = await widget.service.restoreAccount();
    } catch (e) {
      _error = _errorText(e);
    }
    if (!mounted) return;
    setState(() {
      _account = account;
      _checking = false;
    });
    if (account != null) await _resumeOnLaunch();
  }

  Future<void> _signIn() async {
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      final account = await widget.service.signIn();
      if (!mounted) return;
      setState(() {
        _account = account;
        _busy = false;
      });
      await _resumeOnLaunch();
    } catch (e) {
      if (mounted) {
        setState(() {
          _error = _errorText(e);
          _busy = false;
        });
      }
    }
  }

  Future<void> _deleteAccount() async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (dialog) => AlertDialog(
        title: const Text('Supprimer ton compte ?'),
        content: const Text('Ton compte et tes données de jeu sont effacés. C’est définitif.'),
        actions: [
          TextButton(onPressed: () => Navigator.of(dialog).pop(false), child: const Text('Annuler')),
          TextButton(
            onPressed: () => Navigator.of(dialog).pop(true),
            style: TextButton.styleFrom(foregroundColor: AppColors.error),
            child: const Text('Supprimer'),
          ),
        ],
      ),
    );
    if (confirmed == true && mounted) await _leaveAccount(widget.service.deleteAccount);
  }

  Future<void> _signOut() => _leaveAccount(widget.service.signOut);

  /// Déconnexion ou suppression : retour à l'écran de connexion, plus rien à reprendre.
  Future<void> _leaveAccount(Future<void> Function() action) async {
    setState(() => _busy = true);
    try {
      await action();
      await widget.service.session.clearGame();
      if (!mounted) return;
      setState(() {
        _account = null;
        _saved = null;
        _error = null;
      });
    } catch (e) {
      if (mounted) setState(() => _error = _errorText(e));
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  /// Android a pu fermer l'appli en pleine partie : on y retourne sans attendre,
  /// car la position du joueur n'est plus envoyée.
  Future<void> _resumeOnLaunch() async {
    await _loadSaved();
    if (mounted && _saved != null) await _resume();
  }

  Future<void> _loadSaved() async {
    final code = await widget.service.session.currentGame();
    if (mounted && code != _saved) setState(() => _saved = code);
  }

  Future<void> _resume() => _open(() async {
        await widget.service.ensureSignedIn();
        return _saved!;
      });

  @override
  void dispose() {
    _code.dispose();
    _huntMin.dispose();
    _revealEveryMin.dispose();
    _lastRevealEveryMin.dispose();
    _revealSec.dispose();
    _diameter1M.dispose();
    _diameter2M.dispose();
    _diameter3M.dispose();
    super.dispose();
  }

  /// Ouvre la page de création ou celle pour rejoindre, puis la partie obtenue.
  Future<void> _start({
    required String title,
    required String action,
    required List<Widget> fields,
    required Future<String> Function(PlayerProfile profile) submit,
  }) async {
    setState(() => _error = null);
    final account = _account!;
    final profile = PlayerProfile(name: account.name, photo: account.photo);
    final code = await Navigator.of(context).push<String>(MaterialPageRoute(
      builder: (_) => _FormScreen(title: title, action: action, fields: fields, submit: () => submit(profile)),
    ));
    if (code != null && mounted) await _open(() async => code);
  }

  /// Obtient un code de partie, puis ouvre cette partie.
  Future<void> _open(Future<String> Function() action) async {
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      final code = await action();
      if (!mounted) return;
      await Navigator.of(context).push(MaterialPageRoute(
        builder: (_) => LobbyScreen(service: widget.service, code: code),
      ));
      await _loadSaved();
    } catch (e) {
      if (mounted) setState(() => _error = _errorText(e));
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  void _openCreate() => _start(
        title: 'Créer une partie',
        action: 'Créer la partie',
        submit: _create,
        fields: [
          _numberField(_huntMin, 'Durée de la chasse (min)'),
          _numberField(_revealEveryMin, 'Intervalle entre apparitions du cercle (min)'),
          _numberField(_lastRevealEveryMin, 'Intervalle au dernier quart d\'heure (min)'),
          _numberField(_revealSec, 'Durée d\'une apparition (s)'),
          _numberField(_diameter1M, 'Diamètre, première moitié (m)'),
          _numberField(_diameter2M, 'Diamètre, seconde moitié (m)'),
          _numberField(_diameter3M, 'Diamètre, dernier quart d\'heure (m)'),
        ],
      );

  Widget _numberField(TextEditingController controller, String label) => Padding(
        padding: const EdgeInsets.only(bottom: 12),
        child: TextField(
          controller: controller,
          keyboardType: TextInputType.number,
          inputFormatters: [FilteringTextInputFormatter.digitsOnly],
          decoration: InputDecoration(labelText: label, border: const OutlineInputBorder()),
        ),
      );

  void _openJoin() => _start(
        title: 'Rejoindre une partie',
        action: 'Rejoindre',
        submit: _join,
        fields: [
          TextField(
            controller: _code,
            autofocus: true,
            maxLength: 4,
            textCapitalization: TextCapitalization.characters,
            decoration: const InputDecoration(labelText: 'Code de la partie', border: OutlineInputBorder()),
          ),
        ],
      );

  Future<String> _create(PlayerProfile profile) async {
    final settings = GameSettings(
      huntMin: _parse(_huntMin, huntMinRange, 'La durée de la chasse', 'minutes'),
      revealEveryMin: _parse(_revealEveryMin, revealEveryMinRange, "L'intervalle entre apparitions", 'minutes'),
      lastRevealEveryMin: _parse(_lastRevealEveryMin, lastRevealEveryMinRange, "L'intervalle au dernier quart d'heure", 'minutes'),
      revealSec: _parse(_revealSec, revealSecRange, "La durée d'une apparition", 'secondes'),
      diameter1M: _parse(_diameter1M, diameterMRange, 'Le diamètre de la première moitié', 'mètres'),
      diameter2M: _parse(_diameter2M, diameterMRange, 'Le diamètre de la seconde moitié', 'mètres'),
      diameter3M: _parse(_diameter3M, diameterMRange, "Le diamètre du dernier quart d'heure", 'mètres'),
    );
    return widget.service.createGame(profile, settings);
  }

  int _parse(TextEditingController field, (int, int) range, String label, String unit) {
    final v = int.tryParse(field.text.trim());
    if (v == null || v < range.$1 || v > range.$2) {
      throw GameException('$label doit être un entier entre ${range.$1} et ${range.$2} $unit.');
    }
    return v;
  }

  Future<String> _join(PlayerProfile profile) async {
    final code = GameService.normalizeCode(_code.text);
    if (!GameService.isValidCode(code)) throw GameException('Le code a 4 lettres.');
    await widget.service.joinGame(code, profile);
    return code;
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text('Bounty Trail')),
      body: Padding(
        padding: const EdgeInsets.all(24),
        child: ListView(
          children: [
            const Text("Chasse à l'homme géolocalisée", textAlign: TextAlign.center),
            const SizedBox(height: 24),
            if (_checking)
              const Center(child: CircularProgressIndicator())
            else if (_account == null) ...[
              const Text('Connecte-toi pour jouer. Les autres joueurs verront ton nom et ta photo.',
                  textAlign: TextAlign.center),
              const SizedBox(height: 16),
              FilledButton(
                onPressed: _busy ? null : _signIn,
                child: const Text('Se connecter avec Google'),
              ),
            ] else ...[
              if (_saved != null) ...[
                FilledButton(
                  onPressed: _busy ? null : _resume,
                  child: Text('Reprendre la partie $_saved'),
                ),
                const SizedBox(height: 24),
              ],
              Row(children: [
                PlayerAvatar(avatar: 0, photo: _account!.photo, radius: 30),
                const SizedBox(width: 12),
                Expanded(child: Text(_account!.name, style: Theme.of(context).textTheme.titleLarge)),
              ]),
              const SizedBox(height: 24),
              FilledButton(
                onPressed: _busy ? null : _openCreate,
                child: const Text('Créer une partie'),
              ),
              const SizedBox(height: 12),
              OutlinedButton(
                onPressed: _busy ? null : _openJoin,
                child: const Text('Rejoindre une partie'),
              ),
              const SizedBox(height: 12),
              TextButton(onPressed: _busy ? null : _signOut, child: const Text('Se déconnecter')),
              TextButton(
                onPressed: _busy ? null : _deleteAccount,
                style: TextButton.styleFrom(foregroundColor: AppColors.muted),
                child: const Text('Supprimer mon compte'),
              ),
            ],
            if (_error != null) ...[
              const SizedBox(height: 16),
              Text(_error!, style: TextStyle(color: Theme.of(context).colorScheme.error)),
            ],
            const SizedBox(height: 24),
            const PrivacyLink(),
            const VersionLabel(),
          ],
        ),
      ),
    );
  }
}

String _errorText(Object e) => switch (e) {
      GameException() => e.message,
      FirebaseException() => 'Erreur Firebase (${e.plugin}/${e.code}) : ${e.message}',
      _ => 'Erreur de connexion : $e',
    };

/// Formulaire de création ou pour rejoindre ; renvoie le code de la partie à l'accueil.
class _FormScreen extends StatefulWidget {
  const _FormScreen({required this.title, required this.action, required this.fields, required this.submit});

  final String title;
  final String action;
  final List<Widget> fields;
  final Future<String> Function() submit;

  @override
  State<_FormScreen> createState() => _FormScreenState();
}

class _FormScreenState extends State<_FormScreen> {
  bool _busy = false;
  String? _error;

  Future<void> _submit() async {
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      final code = await widget.submit();
      // Page quittée entre-temps : on ne ferme pas celle d'en dessous.
      if (mounted) Navigator.of(context).pop(code);
    } catch (e) {
      if (mounted) {
        setState(() {
          _error = _errorText(e);
          _busy = false;
        });
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: Text(widget.title)),
      body: ListView(
        padding: const EdgeInsets.all(24),
        children: [
          ...widget.fields,
          const SizedBox(height: 16),
          FilledButton(onPressed: _busy ? null : _submit, child: Text(widget.action)),
          if (_error != null) ...[
            const SizedBox(height: 16),
            Text(_error!, style: TextStyle(color: Theme.of(context).colorScheme.error)),
          ],
        ],
      ),
    );
  }
}
