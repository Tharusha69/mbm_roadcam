import 'dart:io';
import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:image_picker/image_picker.dart';
import 'package:path_provider/path_provider.dart';

import '../services.dart';
import '../settings.dart';
import '../stamp.dart';
import '../store.dart';
import '../util.dart';
import 'routes_screen.dart';

/// Pick many photos from the gallery -> stamp them all with the same details and random times.
class BulkScreen extends StatefulWidget {
  const BulkScreen({super.key});

  @override
  State<BulkScreen> createState() => _BulkScreenState();
}

class _BulkScreenState extends State<BulkScreen> {
  List<XFile> _files = [];
  String _type = settings.photoType;
  String _route = settings.route;
  late final TextEditingController _road = TextEditingController(text: settings.road);
  late final TextEditingController _town = TextEditingController(text: settings.town);
  late final TextEditingController _prov = TextEditingController(text: settings.province);
  late final TextEditingController _device = TextEditingController(text: settings.device);
  DateTime _date = DateTime.now();
  TimeOfDay _start = const TimeOfDay(hour: 9, minute: 0);
  TimeOfDay _end = TimeOfDay.fromDateTime(DateTime.now());

  bool _alsoAlbum = true; // also keep a copy in the album when saving to gallery / sharing
  bool _working = false;
  int _done = 0;
  String _label = '';

  @override
  void dispose() {
    _road.dispose();
    _town.dispose();
    _prov.dispose();
    _device.dispose();
    super.dispose();
  }

  Future<void> _pick() async {
    try {
      final f = await ImagePicker().pickMultiImage();
      if (f.isNotEmpty) setState(() => _files = f);
    } catch (e) {
      if (mounted) toast(context, 'Cannot open gallery: $e', error: true);
    }
  }

  Future<void> _pickDate() async {
    final d = await showDatePicker(context: context, initialDate: _date, firstDate: DateTime(2015), lastDate: DateTime(2100));
    if (d != null) setState(() => _date = d);
  }

  Future<void> _pickTime(bool start) async {
    final t = await showTimePicker(context: context, initialTime: start ? _start : _end);
    if (t != null) setState(() => start ? _start = t : _end = t);
  }

  Future<void> _run(String action) async {
    if (_files.isEmpty || _working) return;
    final times = randomTimes(todToMins(_start), todToMins(_end), _files.length);
    final city = [_town.text.trim(), _prov.text.trim()].where((e) => e.isNotEmpty).join(', ');
    final road = _road.text.trim();
    final device = _device.text.trim().isEmpty ? settings.device : _device.text.trim();
    final iso = fmtIso(_date);

    setState(() {
      _working = true;
      _done = 0;
      _label = '';
    });

    final shareBytesList = <Uint8List>[];
    final shareNames = <String>[];
    var errors = 0;
    final tmp = await getTemporaryDirectory();

    for (var i = 0; i < _files.length; i++) {
      try {
        final stamp = stampFor(time: times[i], date: iso, road: road, city: city, coords: LiveGps.coords, device: device);
        final toAlbum = action == 'album' || _alsoAlbum;
        Uint8List stampedBytes;
        if (toAlbum) {
          final r = await renderPair(_files[i].path, stamp: stamp, quality: settings.quality);
          await store.addPhoto(
            original: r.original,
            stamped: r.stamped,
            type: _type,
            date: iso,
            time: times[i],
            road: road,
            city: city,
            coords: LiveGps.coords,
            route: _route,
            device: device,
          );
          stampedBytes = r.stamped;
        } else {
          stampedBytes = await renderStamped(_files[i].path, stamp, quality: settings.quality);
        }
        if (action == 'gallery') {
          final f = File('${tmp.path}/bulk_${DateTime.now().microsecondsSinceEpoch}.jpg');
          await f.writeAsBytes(stampedBytes, flush: true);
          await savePathToGallery(f.path);
          try {
            f.deleteSync();
          } catch (_) {}
        } else if (action == 'share') {
          shareBytesList.add(stampedBytes);
          shareNames.add('RoadCam_${iso}_${times[i].replaceAll(RegExp(r'[: ]'), '-')}_${i + 1}.jpg');
        }
      } catch (e) {
        errors++;
        debugPrint('bulk item $i failed: $e');
      }
      if (!mounted) return;
      setState(() => _done = i + 1);
    }

    try {
      if (action == 'share' && shareBytesList.isNotEmpty) {
        await shareBytes(shareBytesList, shareNames);
      }
    } catch (e) {
      errors++;
      if (mounted) toast(context, 'Share failed: $e', error: true);
    }

    if (!mounted) return;
    setState(() => _working = false);
    final ok = _files.length - errors;
    final extra = (action != 'album' && _alsoAlbum) ? ' + album' : '';
    final where = action == 'album' ? 'added to the album' : (action == 'gallery' ? 'saved to gallery (Pictures/RoadCam)$extra' : 'shared$extra');
    toast(context, errors == 0 ? '✅ $ok photos $where' : '⚠️ $ok done, $errors failed', error: errors > 0 && ok == 0);
  }

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    return Scaffold(
      appBar: AppBar(title: const Text('Bulk stamp')),
      body: AbsorbPointer(
        absorbing: _working,
        child: ListView(
          padding: const EdgeInsets.all(14),
          children: [
            // picker
            InkWell(
              onTap: _pick,
              borderRadius: BorderRadius.circular(16),
              child: Container(
                height: 110,
                decoration: BoxDecoration(
                  border: Border.all(color: cs.primary.withOpacity(0.5), width: 1.5),
                  borderRadius: BorderRadius.circular(16),
                  color: cs.primary.withOpacity(0.06),
                ),
                child: Center(
                  child: Column(mainAxisSize: MainAxisSize.min, children: [
                    Icon(Icons.add_photo_alternate_outlined, size: 34, color: cs.primary),
                    const SizedBox(height: 6),
                    Text(_files.isEmpty ? 'Tap to choose photos' : '${_files.length} photos selected — tap to change',
                        style: const TextStyle(fontWeight: FontWeight.w700)),
                  ]),
                ),
              ),
            ),
            if (_files.isNotEmpty) ...[
              const SizedBox(height: 10),
              SizedBox(
                height: 64,
                child: ListView.separated(
                  scrollDirection: Axis.horizontal,
                  itemCount: _files.length,
                  separatorBuilder: (_, __) => const SizedBox(width: 6),
                  itemBuilder: (_, i) => ClipRRect(
                    borderRadius: BorderRadius.circular(8),
                    child: Image.file(File(_files[i].path), width: 64, height: 64, fit: BoxFit.cover, cacheWidth: 160),
                  ),
                ),
              ),
            ],
            const SizedBox(height: 16),
            _title('Photo type'),
            SegmentedButton<String>(
              segments: const [
                ButtonSegment(value: 'poster', label: Text('Poster'), icon: Icon(Icons.photo_camera_back_outlined)),
                ButtonSegment(value: 'self', label: Text('Self'), icon: Icon(Icons.person_outline)),
              ],
              selected: {_type},
              onSelectionChanged: (s) => setState(() => _type = s.first),
            ),
            const SizedBox(height: 14),
            _title('Route (for the album)'),
            DropdownButtonFormField<String>(
              value: store.routes.any((r) => r.name == _route) ? _route : '',
              decoration: const InputDecoration(border: OutlineInputBorder(), isDense: true),
              items: [
                const DropdownMenuItem(value: '', child: Text('— none —')),
                for (final r in store.routes) DropdownMenuItem(value: r.name, child: Text(r.name)),
                const DropdownMenuItem(value: '__new__', child: Text('+ Add new route')),
              ],
              onChanged: (v) async {
                if (v == '__new__') {
                  final n = await promptNewRoute(context);
                  if (n != null && mounted) setState(() => _route = n);
                  return;
                }
                setState(() => _route = v ?? '');
              },
            ),
            const SizedBox(height: 14),
            _title('Location'),
            TextField(controller: _road, decoration: const InputDecoration(labelText: 'Road name', border: OutlineInputBorder(), isDense: true)),
            const SizedBox(height: 8),
            Row(children: [
              Expanded(child: TextField(controller: _town, decoration: const InputDecoration(labelText: 'Town / City', border: OutlineInputBorder(), isDense: true))),
              const SizedBox(width: 8),
              Expanded(child: TextField(controller: _prov, decoration: const InputDecoration(labelText: 'Province', border: OutlineInputBorder(), isDense: true))),
            ]),
            const SizedBox(height: 14),
            _title('Date & random time window'),
            Row(children: [
              Expanded(child: OutlinedButton.icon(onPressed: _pickDate, icon: const Icon(Icons.event, size: 18), label: Text(fmtIso(_date)))),
            ]),
            const SizedBox(height: 8),
            Row(children: [
              Expanded(child: OutlinedButton.icon(onPressed: () => _pickTime(true), icon: const Icon(Icons.schedule, size: 18), label: Text('From ${minsTo12(todToMins(_start))}'))),
              const SizedBox(width: 8),
              Expanded(child: OutlinedButton.icon(onPressed: () => _pickTime(false), icon: const Icon(Icons.schedule, size: 18), label: Text('To ${minsTo12(todToMins(_end))}'))),
            ]),
            const SizedBox(height: 14),
            _title('Device name on the stamp'),
            TextField(controller: _device, decoration: const InputDecoration(border: OutlineInputBorder(), isDense: true)),
            const SizedBox(height: 20),
            if (_working) ...[
              LinearProgressIndicator(value: _files.isEmpty ? null : _done / _files.length),
              const SizedBox(height: 6),
              Text('Stamping $_done / ${_files.length} …$_label', textAlign: TextAlign.center),
              const SizedBox(height: 10),
            ],
            CheckboxListTile(
              contentPadding: EdgeInsets.zero,
              controlAffinity: ListTileControlAffinity.leading,
              value: _alsoAlbum,
              onChanged: (v) => setState(() => _alsoAlbum = v ?? true),
              title: const Text('Also save to album', style: TextStyle(fontWeight: FontWeight.w700)),
              subtitle: const Text('Gallery / Share දුන්නාමත් album එකට save වෙනවා', style: TextStyle(fontSize: 12)),
            ),
            FilledButton.icon(
              onPressed: _files.isEmpty ? null : () => _run('gallery'),
              icon: const Icon(Icons.download),
              label: const Text('Save all to gallery'),
            ),
            const SizedBox(height: 8),
            Row(children: [
              Expanded(
                child: FilledButton.tonalIcon(
                  onPressed: _files.isEmpty ? null : () => _run('album'),
                  icon: const Icon(Icons.photo_library_outlined),
                  label: const Text('Add to album'),
                ),
              ),
              const SizedBox(width: 8),
              Expanded(
                child: FilledButton.tonalIcon(
                  onPressed: _files.isEmpty ? null : () => _run('share'),
                  icon: const Icon(Icons.share),
                  label: const Text('Share'),
                ),
              ),
            ]),
            const SizedBox(height: 24),
          ],
        ),
      ),
    );
  }

  Widget _title(String t) => Padding(
        padding: const EdgeInsets.only(bottom: 6),
        child: Text(t.toUpperCase(), style: TextStyle(fontSize: 11, fontWeight: FontWeight.w800, letterSpacing: 1.1, color: Theme.of(context).colorScheme.primary)),
      );
}
