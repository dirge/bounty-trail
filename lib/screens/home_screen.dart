import 'package:firebase_core/firebase_core.dart';
import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import '../profile.dart';
import '../services/game_service.dart';
import '../widgets/profile_editor.dart';
import 'lobby_screen.dart';

class HomeScreen extends StatefulWidget {
  const HomeScreen({super.key, required this.service});

  final GameService service;

  @override
  State<HomeScreen> createState() => _HomeScreenState();
}

class _HomeScreenState extends State<HomeScreen> {
  final _name = TextEditingController();
  final _code = TextEditingController();
  final _huntMin = TextEditingController(text: '$defaultHuntMin');
  final _revealEveryMin = TextEditingController(text: '$defaultRevealEveryMin');
  int _color = 0;
  int _avatar = 0;
  bool _busy = false;
  String? _error;
  String? _saved; // partie quittée sans la terminer (appli fermée, retour accidentel)

  @override
  void initState() {
    super.initState();
    _loadProfile();
    _resumeOnLaunch();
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

  /// Pré-remplit le profil enregistré. Sans réseau ou sans profil, on garde les
  /// valeurs par défaut : le joueur les saisit à la main.
  Future<void> _loadProfile() async {
    try {
      final profile = await widget.service.loadProfile();
      if (!mounted || profile == null) return;
      setState(() {
        // Ne pas écraser ce que le joueur a déjà commencé à taper.
        if (_name.text.isEmpty) _name.text = profile.name;
        _color = profile.color;
        _avatar = profile.avatar;
      });
    } catch (_) {}
  }

  @override
  void dispose() {
    _name.dispose();
    _code.dispose();
    _huntMin.dispose();
    _revealEveryMin.dispose();
    super.dispose();
  }

  /// Ouvre la page de création ou celle pour rejoindre, puis la partie obtenue.
  Future<void> _start({
    required String title,
    required String action,
    required List<Widget> fields,
    required Future<String> Function(PlayerProfile profile) submit,
  }) async {
    final name = _name.text.trim();
    if (name.isEmpty) {
      setState(() => _error = 'Choisis un pseudo.');
      return;
    }
    setState(() => _error = null);
    final profile = PlayerProfile(name: name, color: _color, avatar: _avatar);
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
          TextField(
            controller: _huntMin,
            keyboardType: TextInputType.number,
            inputFormatters: [FilteringTextInputFormatter.digitsOnly],
            decoration: const InputDecoration(
              labelText: 'Durée de la chasse (min)',
              border: OutlineInputBorder(),
            ),
          ),
          const SizedBox(height: 12),
          TextField(
            controller: _revealEveryMin,
            keyboardType: TextInputType.number,
            inputFormatters: [FilteringTextInputFormatter.digitsOnly],
            decoration: const InputDecoration(
              labelText: 'Intervalle entre apparitions du cercle (min)',
              helperText: 'Toutes les 5 min pendant le dernier quart d\'heure',
              border: OutlineInputBorder(),
            ),
          ),
        ],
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
    final hunt = _parse(_huntMin.text, huntMinRange, 'La durée de la chasse');
    final every = _parse(_revealEveryMin.text, revealEveryMinRange, "L'intervalle entre apparitions");
    return widget.service.createGame(profile, huntMin: hunt, revealEveryMin: every);
  }

  int _parse(String text, (int, int) range, String label) {
    final v = int.tryParse(text.trim());
    if (v == null || v < range.$1 || v > range.$2) {
      throw GameException('$label doit être un entier entre ${range.$1} et ${range.$2} minutes.');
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
            if (_saved != null) ...[
              FilledButton(
                onPressed: _busy ? null : _resume,
                child: Text('Reprendre la partie $_saved'),
              ),
              const SizedBox(height: 24),
            ],
            TextField(
              controller: _name,
              maxLength: PlayerProfile.maxNameLength,
              decoration: const InputDecoration(labelText: 'Ton pseudo', border: OutlineInputBorder()),
            ),
            ProfileEditor(
              color: _color,
              avatar: _avatar,
              onColor: (i) => setState(() => _color = i),
              onAvatar: (i) => setState(() => _avatar = i),
            ),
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
            if (_error != null) ...[
              const SizedBox(height: 16),
              Text(_error!, style: TextStyle(color: Theme.of(context).colorScheme.error)),
            ],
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
