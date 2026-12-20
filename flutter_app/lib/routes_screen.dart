import 'package:flutter/material.dart';

import '../models.dart';
import '../settings.dart';
import '../store.dart';
import '../util.dart';

class RoutesScreen extends StatefulWidget {
  const RoutesScreen({super.key});

  @override
  State<RoutesScreen> createState() => _RoutesScreenState();
}

class _RoutesScreenState extends State<RoutesScreen> {
  final _ctl = TextEditingController();

  @override
  void dispose() {
    _ctl.dispose();
    super.dispose();
  }

  Future<void> _add() async {
    final name = _ctl.text;
    if (name.trim().isEmpty) return;
    final ok = await store.addRoute(name);
    if (!mounted) return;
    if (ok) {
      _ctl.clear();
    } else {
      toast(context, 'Route already exists', error: true);
    }
  }

  Future<void> _rename(RouteItem r) async {
    final ctl = TextEditingController(text: r.name);
    final name = await showDialog<String>(
      context: context,
      builder: (c) => AlertDialog(
        title: const Text('Rename route'),
        content: TextField(
          controller: ctl,
          autofocus: true,
          textCapitalization: TextCapitalization.characters,
          decoration: const InputDecoration(border: OutlineInputBorder()),
          onSubmitted: (v) => Navigator.pop(c, v),
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(c), child: const Text('Cancel')),
          FilledButton(onPressed: () => Navigator.pop(c, ctl.text), child: const Text('Save')),
        ],
      ),
    );
    if (name == null || !mounted) return;
    final old = r.name;
    final err = await store.renameRoute(r.id, name);
    if (!mounted) return;
    if (err != null) {
      toast(context, err, error: true);
      return;
    }
    if (settings.route == old) settings.update(() => settings.route = r.name);
    toast(context, 'Route renamed');
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text('Routes')),
      body: AnimatedBuilder(
        animation: store,
        builder: (context, _) => Column(
          children: [
            Padding(
              padding: const EdgeInsets.all(12),
              child: Row(children: [
                Expanded(
                  child: TextField(
                    controller: _ctl,
                    textCapitalization: TextCapitalization.characters,
                    decoration: const InputDecoration(hintText: 'e.g. PITIGALA - NIYAGAMA', border: OutlineInputBorder()),
                    onSubmitted: (_) => _add(),
                  ),
                ),
                const SizedBox(width: 8),
                FilledButton(onPressed: _add, child: const Text('Add')),
              ]),
            ),
            Expanded(
              child: store.routes.isEmpty
                  ? const Center(child: Text('No routes yet. Add one above.'))
                  : ListView(
                      children: [
                        for (final r in store.routes)
                          ListTile(
                            leading: const Icon(Icons.route_outlined),
                            title: Text(r.name),
                            subtitle: Text('${store.photos.where((p) => p.route == r.name).length} photos'),
                            trailing: Row(mainAxisSize: MainAxisSize.min, children: [
                              IconButton(icon: const Icon(Icons.edit_outlined), tooltip: 'Rename', onPressed: () => _rename(r)),
                              IconButton(
                              icon: const Icon(Icons.delete_outline),
                              onPressed: () async {
                                final ok = await showDialog<bool>(
                                  context: context,
                                  builder: (c) => AlertDialog(
                                    title: const Text('Delete route?'),
                                    content: Text('"${r.name}" will be removed. Photos keep their stamp.'),
                                    actions: [
                                      TextButton(onPressed: () => Navigator.pop(c, false), child: const Text('Cancel')),
                                      FilledButton(onPressed: () => Navigator.pop(c, true), child: const Text('Delete')),
                                    ],
                                  ),
                                );
                                if (ok == true) await store.deleteRoute(r.id);
                              },
                            ),
                            ]),
                          ),
                      ],
                    ),
            ),
          ],
        ),
      ),
    );
  }
}

/// Small dialog to create a route quickly. Returns the new (upper-cased) name, or null.
Future<String?> promptNewRoute(BuildContext context) async {
  final ctl = TextEditingController();
  final name = await showDialog<String>(
    context: context,
    builder: (c) => AlertDialog(
      title: const Text('New route'),
      content: TextField(
        controller: ctl,
        autofocus: true,
        textCapitalization: TextCapitalization.characters,
        decoration: const InputDecoration(hintText: 'e.g. PITIGALA - NIYAGAMA', border: OutlineInputBorder()),
        onSubmitted: (v) => Navigator.pop(c, v),
      ),
      actions: [
        TextButton(onPressed: () => Navigator.pop(c), child: const Text('Cancel')),
        FilledButton(onPressed: () => Navigator.pop(c, ctl.text), child: const Text('Add')),
      ],
    ),
  );
  if (name == null || name.trim().isEmpty) return null;
  final n = name.trim().toUpperCase();
  await store.addRoute(n); // if it already exists we just select it
  return n;
}
