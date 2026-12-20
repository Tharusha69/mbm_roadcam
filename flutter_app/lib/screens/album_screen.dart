import 'dart:io';

import 'package:flutter/material.dart';

import '../models.dart';
import '../services.dart';
import '../store.dart';
import '../util.dart';
import 'restamp_sheet.dart';
import 'routes_screen.dart';
import 'viewer_screen.dart';

class AlbumScreen extends StatefulWidget {
  const AlbumScreen({super.key});

  @override
  State<AlbumScreen> createState() => _AlbumScreenState();
}

class _AlbumScreenState extends State<AlbumScreen> {
  String _type = 'all'; // all | poster | self
  String? _date; // ISO
  String _route = ''; // '' = all
  final Set<int> _sel = {};
  bool _busy = false;

  bool get _selecting => _sel.isNotEmpty;

  List<Photo> _filtered() {
    final l = store.photos.where((p) {
      if (_type != 'all' && p.type != _type) return false;
      if (_date != null && p.date != _date) return false;
      if (_route.isNotEmpty && p.route != _route) return false;
      return true;
    }).toList();
    l.sort((a, b) {
      final c = b.date.compareTo(a.date);
      if (c != 0) return c;
      final t = timeToMins(b.time).compareTo(timeToMins(a.time));
      if (t != 0) return t;
      return b.id.compareTo(a.id);
    });
    return l;
  }

  List<Photo> _selected() => store.photos.where((p) => _sel.contains(p.id)).toList();

  Future<void> _guard(Future<void> Function() job, {String? ok}) async {
    setState(() => _busy = true);
    try {
      await job();
      if (mounted && ok != null) toast(context, ok);
    } catch (e) {
      if (mounted) toast(context, '$e', error: true);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _pickDate() async {
    final d = await showDatePicker(
      context: context,
      initialDate: _date == null ? DateTime.now() : parseIso(_date!),
      firstDate: DateTime(2015),
      lastDate: DateTime(2100),
    );
    if (d != null) setState(() => _date = fmtIso(d));
  }

  Future<void> _delete() async {
    final list = _selected();
    final ok = await showDialog<bool>(
      context: context,
      builder: (c) => AlertDialog(
        title: Text('Delete ${list.length} photo(s)?'),
        content: const Text('The photo and its original are removed from this phone.'),
        actions: [
          TextButton(onPressed: () => Navigator.pop(c, false), child: const Text('Cancel')),
          FilledButton(onPressed: () => Navigator.pop(c, true), child: const Text('Delete')),
        ],
      ),
    );
    if (ok != true) return;
    await _guard(() async {
      await store.deletePhotos(list.map((e) => e.id));
      setState(_sel.clear);
    }, ok: '🗑 Deleted ${list.length} photo(s)');
  }

  Future<void> _deleteByDate() async {
    if (_date == null) {
      toast(context, 'Choose a date filter first (calendar icon)', error: true);
      return;
    }
    final list = store.photos.where((p) => p.date == _date).toList();
    if (list.isEmpty) return;
    final ok = await showDialog<bool>(
      context: context,
      builder: (c) => AlertDialog(
        title: Text('Delete all photos of $_date?'),
        content: Text('${list.length} photo(s) will be removed.'),
        actions: [
          TextButton(onPressed: () => Navigator.pop(c, false), child: const Text('Cancel')),
          FilledButton(onPressed: () => Navigator.pop(c, true), child: const Text('Delete')),
        ],
      ),
    );
    if (ok == true) await _guard(() => store.deletePhotos(list.map((e) => e.id)), ok: '🗑 Deleted ${list.length} photo(s)');
  }

  Future<void> _assignRoute() async {
    final list = _selected();
    final chosen = await showModalBottomSheet<String>(
      context: context,
      builder: (c) => SafeArea(
        child: ListView(
          shrinkWrap: true,
          children: [
            const ListTile(title: Text('Assign route', style: TextStyle(fontWeight: FontWeight.w800))),
            ListTile(leading: const Icon(Icons.block), title: const Text('No route'), onTap: () => Navigator.pop(c, '')),
            for (final r in store.routes) ListTile(leading: const Icon(Icons.route_outlined), title: Text(r.name), onTap: () => Navigator.pop(c, r.name)),
            ListTile(
              leading: const Icon(Icons.add),
              title: const Text('Add new route'),
              onTap: () async {
                Navigator.pop(c);
                final n = await promptNewRoute(context);
                if (n == null || !mounted) return;
                await _applyRoute(list, n);
              },
            ),
            ListTile(
              leading: const Icon(Icons.settings_outlined),
              title: const Text('Manage routes…'),
              onTap: () {
                Navigator.pop(c);
                Navigator.of(context).push(MaterialPageRoute(builder: (_) => const RoutesScreen()));
              },
            ),
          ],
        ),
      ),
    );
    if (chosen == null) return;
    await _applyRoute(list, chosen);
  }

  Future<void> _applyRoute(List<Photo> list, String chosen) async {
    await _guard(() async {
      for (final p in list) {
        p.route = chosen;
      }
      await store.commit();
    }, ok: '✅ Route updated');
  }

  Future<void> _restamp() async {
    final list = _selected();
    final done = await showRestampSheet(context, list);
    if (done == true && mounted) setState(_sel.clear);
  }

  @override
  Widget build(BuildContext context) {
    return PopScope(
      canPop: !_selecting,
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop && _selecting) setState(_sel.clear);
      },
      child: AnimatedBuilder(
        animation: store,
        builder: (context, _) {
          final list = _filtered();
          return Scaffold(
            appBar: _selecting
                ? AppBar(
                    leading: IconButton(icon: const Icon(Icons.close), onPressed: () => setState(_sel.clear)),
                    title: Text('${_sel.length} selected'),
                    actions: [
                      IconButton(
                        tooltip: 'Select all',
                        icon: const Icon(Icons.select_all),
                        onPressed: () => setState(() => _sel.addAll(list.map((e) => e.id))),
                      ),
                    ],
                  )
                : AppBar(
                    title: Text('Album (${list.length})'),
                    actions: [
                      IconButton(tooltip: 'Filter by date', icon: Icon(_date == null ? Icons.event : Icons.event_available), onPressed: _pickDate),
                      IconButton(tooltip: 'Routes', icon: const Icon(Icons.route_outlined), onPressed: () => Navigator.of(context).push(MaterialPageRoute(builder: (_) => const RoutesScreen()))),
                      PopupMenuButton<String>(
                        onSelected: (v) {
                          if (v == 'bydate') _deleteByDate();
                        },
                        itemBuilder: (_) => const [PopupMenuItem(value: 'bydate', child: Text('Delete all of filtered date'))],
                      ),
                    ],
                  ),
            body: Column(
              children: [
                _filters(),
                if (_busy) const LinearProgressIndicator(),
                Expanded(
                  child: list.isEmpty
                      ? const Center(child: Text('No photos'))
                      : GridView.builder(
                          padding: const EdgeInsets.all(4),
                          gridDelegate: const SliverGridDelegateWithFixedCrossAxisCount(crossAxisCount: 3, mainAxisSpacing: 4, crossAxisSpacing: 4),
                          itemCount: list.length,
                          itemBuilder: (_, i) => _tile(list, i),
                        ),
                ),
              ],
            ),
            bottomNavigationBar: _selecting ? _selectBar() : null,
          );
        },
      ),
    );
  }

  Widget _filters() {
    final cs = Theme.of(context).colorScheme;
    Widget chip(String v, String label) => Padding(
          padding: const EdgeInsets.only(right: 6),
          child: ChoiceChip(label: Text(label), selected: _type == v, onSelected: (_) => setState(() => _type = v)),
        );
    return SingleChildScrollView(
      scrollDirection: Axis.horizontal,
      padding: const EdgeInsets.fromLTRB(10, 6, 10, 2),
      child: Row(children: [
        chip('all', 'All'),
        chip('poster', 'Poster'),
        chip('self', 'Self'),
        if (_date != null)
          Padding(
            padding: const EdgeInsets.only(right: 6),
            child: InputChip(label: Text(_date!), onDeleted: () => setState(() => _date = null), avatar: Icon(Icons.event, size: 16, color: cs.primary)),
          ),
        if (store.routes.isNotEmpty)
          Padding(
            padding: const EdgeInsets.only(right: 6),
            child: PopupMenuButton<String>(
              onSelected: (v) => setState(() => _route = v),
              itemBuilder: (_) => [
                const PopupMenuItem(value: '', child: Text('All routes')),
                for (final r in store.routes) PopupMenuItem(value: r.name, child: Text(r.name)),
              ],
              child: Chip(
                avatar: Icon(Icons.route_outlined, size: 16, color: cs.primary),
                label: Text(_route.isEmpty ? 'Route' : _route),
              ),
            ),
          ),
      ]),
    );
  }

  Widget _tile(List<Photo> list, int i) {
    final p = list[i];
    final sel = _sel.contains(p.id);
    final cs = Theme.of(context).colorScheme;
    return GestureDetector(
      onLongPress: () => setState(() => _sel.add(p.id)),
      onTap: () {
        if (_selecting) {
          setState(() => sel ? _sel.remove(p.id) : _sel.add(p.id));
        } else {
          Navigator.of(context).push(MaterialPageRoute(builder: (_) => ViewerScreen(ids: list.map((e) => e.id).toList(), index: i)));
        }
      },
      child: Stack(
        fit: StackFit.expand,
        children: [
          ClipRRect(
            borderRadius: BorderRadius.circular(8),
            child: Image.file(File(store.path(p.stamped)), fit: BoxFit.cover, cacheWidth: 360, gaplessPlayback: true, errorBuilder: (_, __, ___) => const ColoredBox(color: Colors.black12, child: Icon(Icons.broken_image))),
          ),
          Positioned(
            left: 4,
            top: 4,
            child: Container(
              padding: const EdgeInsets.all(3),
              decoration: BoxDecoration(color: Colors.black54, borderRadius: BorderRadius.circular(6)),
              child: Icon(p.type == 'self' ? Icons.person : Icons.photo_camera, size: 12, color: Colors.white),
            ),
          ),
          if (p.route.isNotEmpty)
            Positioned(
              left: 4,
              right: 4,
              bottom: 4,
              child: Container(
                padding: const EdgeInsets.symmetric(horizontal: 5, vertical: 2),
                decoration: BoxDecoration(color: Colors.black54, borderRadius: BorderRadius.circular(6)),
                child: Text(p.route, maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(color: Colors.white, fontSize: 9, fontWeight: FontWeight.w700)),
              ),
            ),
          if (sel)
            Container(
              decoration: BoxDecoration(color: cs.primary.withOpacity(0.35), borderRadius: BorderRadius.circular(8), border: Border.all(color: cs.primary, width: 3)),
              child: Align(alignment: Alignment.topRight, child: Padding(padding: const EdgeInsets.all(4), child: Icon(Icons.check_circle, color: cs.primary))),
            ),
        ],
      ),
    );
  }

  Widget _selectBar() {
    Widget b(IconData icon, String label, VoidCallback onTap) => Expanded(
          child: InkWell(
            onTap: _busy ? null : onTap,
            child: Padding(
              padding: const EdgeInsets.symmetric(vertical: 8),
              child: Column(mainAxisSize: MainAxisSize.min, children: [
                Icon(icon),
                const SizedBox(height: 2),
                Text(label, style: const TextStyle(fontSize: 10, fontWeight: FontWeight.w700)),
              ]),
            ),
          ),
        );
    return Material(
      elevation: 8,
      child: SafeArea(
        child: Row(children: [
          b(Icons.download, 'Save', () => _guard(() => savePhotosToGallery(_selected()).then((_) {}), ok: '⬇️ Saved to gallery (Pictures/RoadCam)')),
          b(Icons.share, 'Share', () => _guard(() => sharePhotos(_selected()))),
          b(Icons.edit_calendar_outlined, 'Re-stamp', _restamp),
          b(Icons.route_outlined, 'Route', _assignRoute),
          b(Icons.delete_outline, 'Delete', _delete),
        ]),
      ),
    );
  }
}
