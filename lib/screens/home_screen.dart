import 'package:firebase_core/firebase_core.dart';
import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import '../services/game_service.dart';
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
  bool _busy = false;
  String? _error;

  @override
  void dispose() {
    _name.dispose();
    _code.dispose();
    _huntMin.dispose();
    _revealEveryMin.dispose();
    super.dispose();
  }

  Future<void> _run(Future<String> Function(String name) action) async {
    final name = _name.text.trim();
    if (name.isEmpty) {
      setState(() => _error = 'Choisis un pseudo.');
      return;
    }
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      final code = await action(name);
      if (!mounted) return;
      await Navigator.of(context).push(MaterialPageRoute(
        builder: (_) => LobbyScreen(service: widget.service, code: code),
      ));
    } on GameException catch (e) {
      if (mounted) setState(() => _error = e.message);
    } on FirebaseException catch (e) {
      if (mounted) setState(() => _error = 'Erreur Firebase (${e.plugin}/${e.code}) : ${e.message}');
    } catch (e) {
      if (mounted) setState(() => _error = 'Erreur de connexion : $e');
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<String> _create(String name) {
    final hunt = _parse(_huntMin.text, huntMinRange, 'La durée de la chasse');
    final every = _parse(_revealEveryMin.text, revealEveryMinRange, "L'intervalle entre apparitions");
    return widget.service.createGame(name, huntMin: hunt, revealEveryMin: every);
  }

  int _parse(String text, (int, int) range, String label) {
    final v = int.tryParse(text.trim());
    if (v == null || v < range.$1 || v > range.$2) {
      throw GameException('$label doit être un entier entre ${range.$1} et ${range.$2} minutes.');
    }
    return v;
  }

  Future<String> _join(String name) async {
    final code = GameService.normalizeCode(_code.text);
    if (!GameService.isValidCode(code)) throw GameException('Le code a 4 lettres.');
    await widget.service.joinGame(code, name);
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
            TextField(
              controller: _name,
              maxLength: 20,
              decoration: const InputDecoration(labelText: 'Ton pseudo', border: OutlineInputBorder()),
            ),
            const SizedBox(height: 12),
            TextField(
              controller: _huntMin,
              keyboardType: TextInputType.number,
              inputFormatters: [FilteringTextInputFormatter.digitsOnly],
              decoration: const InputDecoration(
                labelText: 'Durée de la chasse (min)',
                helperText: 'Après 10 min d\'avance du fugitif',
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
            const SizedBox(height: 12),
            FilledButton(
              onPressed: _busy ? null : () => _run(_create),
              child: const Text('Créer une partie'),
            ),
            const SizedBox(height: 24),
            TextField(
              controller: _code,
              maxLength: 4,
              textCapitalization: TextCapitalization.characters,
              decoration: const InputDecoration(labelText: 'Code de la partie', border: OutlineInputBorder()),
            ),
            OutlinedButton(
              onPressed: _busy ? null : () => _run(_join),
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
