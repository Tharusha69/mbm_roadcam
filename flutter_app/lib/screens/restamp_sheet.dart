import 'package:flutter/material.dart';

import '../models.dart';
import '../services.dart';
import '../store.dart';
import '../util.dart';

/// Edit the details of one or many photos and re-draw their stamp from the ORIGINAL files.
Future<bool?> showRestampSheet(BuildContext context, List<Photo> photos) {
  return showModalBottomSheet<bool>(
    context: context,
    isScrollControlled: true,
    useSafeArea: true,
    showDragHandle: true,
    builder: (_) => _RestampForm(photos: photos),
  );
}

class _RestampForm extends StatefulWidget {
  final List<Photo> photos;
  const _RestampForm({required this.photos});

  @override
  State<_RestampForm> createState() => _RestampFormState();
}

class _RestampFormState extends State<_RestampForm> {
  bool get _single => widget.photos.length == 1;

  String _type = 'keep'; // keep | poster | self
  String _route = '__keep__'; // __keep__ | '' | name
  late final TextEditingController _road;
  late final TextEditingController _town;
  late final TextEditingController _prov;
  late final TextEditingController _device;
  DateTime? _date;
  String _timeMode = 'keep'; // keep | set | random
  TimeOfDay _t = const TimeOfDay(hour: 12, minute: 0);
  TimeOfDay _start = const TimeOfDay(hour: 9, minute: 0);
  TimeOfDay _end = const TimeOfDay(hour: 17, minute: 0);

  bool _working = false;
  int _done = 0;

  @override
  void initState() {
    super.initState();
    final p = widget.photos.first;
    final parts = p.city.split(',').map((e) => e.trim()).where((e) => e.isNotEmpty).toList();
    _road = TextEditingController(text: _single ? p.road : '');
    _town = TextEditingController(text: _single && parts.isNotEmpty ? parts.first : '');
    _prov = TextEditingController(text: _single && parts.length > 1 ? parts.sublist(1).join(', ') : '');
    _device = TextEditingController(text: _single ? p.device : '');
    if (_single) _t = minsToTod(timeToMins(p.time));
  }

  @override
  void dispose() {
    _road.dispose();
    _town.dispose();
    _prov.dispose();
    _device.dispose();
    super.dispose();
  }

  Future<void> _apply() async {
    setState(() {
      _working = true;
      _done = 0;
    });
    final list = widget.photos;
    final times = _timeMode == 'random' ? randomTimes(todToMins(_start), todToMins(_end), list.length) : <String>[];
    var errors = 0;
    for (var i = 0; i < list.length; i++) {
      final p = list[i];
      try {
        if (_type != 'keep') p.type = _type;
        if (_route != '__keep__') p.route = _route;
        if (_single) {
          p.road = _road.text.trim();
          p.city = [_town.text.trim(), _prov.text.trim()].where((e) => e.isNotEmpty).join(', ');
          p.device = _device.text.trim().isEmpty ? p.device : _device.text.trim();
        } else {
          if (_road.text.trim().isNotEmpty) p.road = _road.text.trim();
          if (_town.text.trim().isNotEmpty || _prov.text.trim().isNotEmpty) {
            p.city = [_town.text.trim(), _prov.text.trim()].where((e) => e.isNotEmpty).join(', ');
          }
          if (_device.text.trim().isNotEmpty) p.device = _device.text.trim();
        }
        if (_date != null) p.date = fmtIso(_date!);
        if (_timeMode == 'set') p.time = minsTo12(todToMins(_t));
        if (_timeMode == 'random') p.time = times[i];
        await restampPhoto(p);
      } catch (e) {
        errors++;
        debugPrint('restamp failed: $e');
      }
      if (!mounted) return;
      setState(() => _done = i + 1);
    }
    await store.commit();
    if (!mounted) return;
    Navigator.of(context).pop(true);
    toast(context, errors == 0 ? '✅ Re-stamped ${list.length} photo(s)' : '⚠️ ${list.length - errors} done, $errors failed', error: errors == list.length);
  }

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    final inset = MediaQuery.of(context).viewInsets.bottom;
    Widget title(String t) => Padding(
          padding: const EdgeInsets.only(top: 14, bottom: 6),
          child: Text(t.toUpperCase(), style: TextStyle(fontSize: 11, fontWeight: FontWeight.w800, letterSpacing: 1.1, color: cs.primary)),
        );
    const dec = InputDecoration(border: OutlineInputBorder(), isDense: true);
    final hint = _single ? '' : 'keep';

    return Padding(
      padding: EdgeInsets.only(bottom: inset),
      child: AbsorbPointer(
        absorbing: _working,
        child: ListView(
          shrinkWrap: true,
          padding: const EdgeInsets.fromLTRB(16, 0, 16, 16),
          children: [
            Text(_single ? 'Re-stamp photo' : 'Re-stamp ${widget.photos.length} photos', style: const TextStyle(fontSize: 18, fontWeight: FontWeight.w800)),
            if (!_single) const Padding(padding: EdgeInsets.only(top: 4), child: Text('Empty fields keep each photo\'s own value.', style: TextStyle(fontSize: 12))),
            title('Photo type'),
            SegmentedButton<String>(
              segments: const [
                ButtonSegment(value: 'keep', label: Text('Keep')),
                ButtonSegment(value: 'poster', label: Text('Poster')),
                ButtonSegment(value: 'self', label: Text('Self')),
              ],
              selected: {_type},
              onSelectionChanged: (s) => setState(() => _type = s.first),
            ),
            title('Route'),
            DropdownButtonFormField<String>(
              value: (_route == '__keep__' || _route == '' || store.routes.any((r) => r.name == _route)) ? _route : '__keep__',
              decoration: dec,
              items: [
                const DropdownMenuItem(value: '__keep__', child: Text('Keep')),
                const DropdownMenuItem(value: '', child: Text('— none —')),
                for (final r in store.routes) DropdownMenuItem(value: r.name, child: Text(r.name)),
              ],
              onChanged: (v) => setState(() => _route = v ?? '__keep__'),
            ),
            title('Location'),
            TextField(controller: _road, decoration: dec.copyWith(labelText: 'Road name', hintText: hint)),
            const SizedBox(height: 8),
            Row(children: [
              Expanded(child: TextField(controller: _town, decoration: dec.copyWith(labelText: 'Town / City', hintText: hint))),
              const SizedBox(width: 8),
              Expanded(child: TextField(controller: _prov, decoration: dec.copyWith(labelText: 'Province', hintText: hint))),
            ]),
            title('Date'),
            Row(children: [
              Expanded(
                child: OutlinedButton.icon(
                  icon: const Icon(Icons.event, size: 18),
                  label: Text(_date == null ? 'Keep date' : fmtIso(_date!)),
                  onPressed: () async {
                    final d = await showDatePicker(
                      context: context,
                      initialDate: _date ?? parseIso(widget.photos.first.date),
                      firstDate: DateTime(2015),
                      lastDate: DateTime(2100),
                    );
                    if (d != null) setState(() => _date = d);
                  },
                ),
              ),
              if (_date != null) IconButton(onPressed: () => setState(() => _date = null), icon: const Icon(Icons.close)),
            ]),
            title('Time'),
            SegmentedButton<String>(
              segments: const [
                ButtonSegment(value: 'keep', label: Text('Keep')),
                ButtonSegment(value: 'set', label: Text('Set')),
                ButtonSegment(value: 'random', label: Text('Random')),
              ],
              selected: {_timeMode},
              onSelectionChanged: (s) => setState(() => _timeMode = s.first),
            ),
            if (_timeMode == 'set')
              Padding(
                padding: const EdgeInsets.only(top: 8),
                child: OutlinedButton.icon(
                  icon: const Icon(Icons.schedule, size: 18),
                  label: Text(minsTo12(todToMins(_t))),
                  onPressed: () async {
                    final t = await showTimePicker(context: context, initialTime: _t);
                    if (t != null) setState(() => _t = t);
                  },
                ),
              ),
            if (_timeMode == 'random')
              Padding(
                padding: const EdgeInsets.only(top: 8),
                child: Row(children: [
                  Expanded(
                    child: OutlinedButton.icon(
                      icon: const Icon(Icons.schedule, size: 18),
                      label: Text('From ${minsTo12(todToMins(_start))}'),
                      onPressed: () async {
                        final t = await showTimePicker(context: context, initialTime: _start);
                        if (t != null) setState(() => _start = t);
                      },
                    ),
                  ),
                  const SizedBox(width: 8),
                  Expanded(
                    child: OutlinedButton.icon(
                      icon: const Icon(Icons.schedule, size: 18),
                      label: Text('To ${minsTo12(todToMins(_end))}'),
                      onPressed: () async {
                        final t = await showTimePicker(context: context, initialTime: _end);
                        if (t != null) setState(() => _end = t);
                      },
                    ),
                  ),
                ]),
              ),
            title('Device name'),
            TextField(controller: _device, decoration: dec.copyWith(hintText: hint)),
            const SizedBox(height: 18),
            if (_working) ...[
              LinearProgressIndicator(value: _done / widget.photos.length),
              const SizedBox(height: 6),
              Text('Re-stamping $_done / ${widget.photos.length} …', textAlign: TextAlign.center),
              const SizedBox(height: 8),
            ],
            FilledButton.icon(onPressed: _working ? null : _apply, icon: const Icon(Icons.check), label: const Text('Apply & re-stamp')),
          ],
        ),
      ),
    );
  }
}
