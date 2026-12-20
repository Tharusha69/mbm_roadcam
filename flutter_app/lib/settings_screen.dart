import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';

import '../settings.dart';
import '../store.dart';
import '../updater.dart';
import '../util.dart';
import 'routes_screen.dart';

class SettingsScreen extends StatefulWidget {
  const SettingsScreen({super.key});

  @override
  State<SettingsScreen> createState() => _SettingsScreenState();
}

class _SettingsScreenState extends State<SettingsScreen> {
  late final TextEditingController _road = TextEditingController(text: settings.road);
  late final TextEditingController _town = TextEditingController(text: settings.town);
  late final TextEditingController _prov = TextEditingController(text: settings.province);
  late final TextEditingController _device = TextEditingController(text: settings.device);

  String _version = '';
  int _bytes = 0;

  UpdateInfo? _upd;
  String _updMsg = 'Not checked yet';
  bool _checking = false;
  bool _installing = false;
  double _progress = 0;
  bool _bkBusy = false;
  double _bkProgress = 0;

  Future<void> _backup() async {
    if (_bkBusy) return;
    setState(() {
      _bkBusy = true;
      _bkProgress = 0;
    });
    try {
      final f = await store.createBackup(onProgress: (v) {
        if (mounted) setState(() => _bkProgress = v);
      });
      await store.shareBackup(f);
    } catch (e) {
      if (mounted) toast(context, 'Backup failed: $e', error: true);
    } finally {
      if (mounted) setState(() => _bkBusy = false);
    }
  }

  Future<void> _restore() async {
    if (_bkBusy) return;
    try {
      final r = await FilePicker.platform.pickFiles(type: FileType.any);
      final path = r?.files.single.path;
      if (path == null) return;
      setState(() {
        _bkBusy = true;
        _bkProgress = 0;
      });
      final n = await store.restoreBackup(path, onProgress: (v) {
        if (mounted) setState(() => _bkProgress = v);
      });
      await _loadMeta();
      if (mounted) toast(context, n == 0 ? 'Nothing new to restore (all photos already here)' : '✅ Restored $n photo(s)');
    } catch (e) {
      if (mounted) toast(context, 'Restore failed: $e', error: true);
    } finally {
      if (mounted) setState(() => _bkBusy = false);
    }
  }

  @override
  void initState() {
    super.initState();
    _loadMeta();
    settings.addListener(_syncFields);
  }

  @override
  void dispose() {
    settings.removeListener(_syncFields);
    _road.dispose();
    _town.dispose();
    _prov.dispose();
    _device.dispose();
    super.dispose();
  }

  // GPS auto-fill updates these values in the background
  void _syncFields() {
    if (!mounted) return;
    if (_road.text != settings.road) _road.text = settings.road;
    if (_town.text != settings.town) _town.text = settings.town;
    if (_prov.text != settings.province) _prov.text = settings.province;
  }

  Future<void> _loadMeta() async {
    final pi = await Updater.info();
    final b = await store.usedBytes();
    if (mounted) {
      setState(() {
        _version = 'v${pi.version} (build ${pi.buildNumber})';
        _bytes = b;
      });
    }
  }

  Future<void> _check() async {
    setState(() {
      _checking = true;
      _updMsg = 'Checking…';
    });
    try {
      final u = await Updater.check();
      if (!mounted) return;
      setState(() {
        _upd = u;
        _updMsg = u.newer ? 'Update available: ${u.tag} (${fmtBytes(u.size)})' : 'You have the latest version (${u.tag})';
      });
    } catch (e) {
      if (mounted) setState(() => _updMsg = '$e'.replaceFirst('Exception: ', ''));
    } finally {
      if (mounted) setState(() => _checking = false);
    }
  }

  Future<void> _install() async {
    var u = _upd;
    if (u == null) {
      await _check();
      u = _upd;
    }
    if (u == null || !mounted) return;
    final target = u;
    final ok = await showDialog<bool>(
      context: context,
      builder: (c) => AlertDialog(
        title: Text(target.newer ? 'Update to ${target.tag}?' : 'Re-install ${target.tag}?'),
        content: Text('Download ${fmtBytes(target.size)} and install it over this app.\nYour album stays on the phone.'),
        actions: [
          TextButton(onPressed: () => Navigator.pop(c, false), child: const Text('Cancel')),
          FilledButton(onPressed: () => Navigator.pop(c, true), child: const Text('Install')),
        ],
      ),
    );
    if (ok != true) return;
    setState(() {
      _installing = true;
      _progress = 0;
      _updMsg = 'Downloading…';
    });
    try {
      await Updater.install(target, (p) {
        if (mounted) setState(() => _progress = p);
      });
      if (mounted) setState(() => _updMsg = 'Installer opened — tap "Update" / "Install".');
    } catch (e) {
      if (mounted) setState(() => _updMsg = '$e'.replaceFirst('Exception: ', ''));
    } finally {
      if (mounted) setState(() => _installing = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    return Scaffold(
      appBar: AppBar(title: const Text('Settings')),
      body: AnimatedBuilder(
        animation: settings,
        builder: (context, _) => ListView(
          padding: const EdgeInsets.fromLTRB(16, 4, 16, 28),
          children: [
            _title('Appearance'),
            SegmentedButton<String>(
              segments: const [
                ButtonSegment(value: 'system', label: Text('Auto'), icon: Icon(Icons.brightness_auto)),
                ButtonSegment(value: 'dark', label: Text('Dark'), icon: Icon(Icons.dark_mode_outlined)),
                ButtonSegment(value: 'light', label: Text('Light'), icon: Icon(Icons.light_mode_outlined)),
              ],
              selected: {settings.themeMode},
              onSelectionChanged: (s) => settings.update(() => settings.themeMode = s.first),
            ),
            const SizedBox(height: 14),
            Wrap(spacing: 10, children: [
              for (final k in accentDark.keys)
                GestureDetector(
                  onTap: () => settings.update(() => settings.accent = k),
                  child: Container(
                    width: 38,
                    height: 38,
                    decoration: BoxDecoration(
                      color: accentDark[k],
                      shape: BoxShape.circle,
                      border: Border.all(color: settings.accent == k ? cs.onSurface : Colors.transparent, width: 3),
                    ),
                    child: settings.accent == k ? const Icon(Icons.check, color: Colors.black, size: 20) : null,
                  ),
                ),
            ]),
            _title('Camera & stamp'),
            const Text('Device model on the stamp', style: TextStyle(fontSize: 12)),
            const SizedBox(height: 6),
            Wrap(spacing: 6, runSpacing: 2, children: [
              for (final d in devices)
                ChoiceChip(
                  label: Text(d),
                  selected: settings.device == d,
                  onSelected: (_) {
                    _device.text = d;
                    settings.update(() => settings.device = d);
                  },
                ),
            ]),
            const SizedBox(height: 8),
            TextField(
              controller: _device,
              decoration: const InputDecoration(labelText: 'Custom device name', border: OutlineInputBorder(), isDense: true),
              onChanged: (v) => settings.update(() => settings.device = v),
            ),
            const SizedBox(height: 14),
            const Text('Default photo type', style: TextStyle(fontSize: 12)),
            const SizedBox(height: 6),
            SegmentedButton<String>(
              segments: const [
                ButtonSegment(value: 'poster', label: Text('Poster'), icon: Icon(Icons.photo_camera_back_outlined)),
                ButtonSegment(value: 'self', label: Text('Self'), icon: Icon(Icons.person_outline)),
              ],
              selected: {settings.photoType},
              onSelectionChanged: (s) => settings.update(() => settings.photoType = s.first),
            ),
            const SizedBox(height: 14),
            Row(children: [
              Expanded(
                child: DropdownButtonFormField<String>(
                  value: settings.aspect,
                  decoration: const InputDecoration(labelText: 'Aspect ratio', border: OutlineInputBorder(), isDense: true),
                  items: [for (final k in aspects.keys) DropdownMenuItem(value: k, child: Text(k))],
                  onChanged: (v) => settings.update(() => settings.aspect = v ?? '9:16'),
                ),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: DropdownButtonFormField<String>(
                  value: settings.resolution,
                  decoration: const InputDecoration(labelText: 'Camera quality', border: OutlineInputBorder(), isDense: true),
                  items: const [
                    DropdownMenuItem(value: 'high', child: Text('1080p')),
                    DropdownMenuItem(value: 'ultra', child: Text('4K')),
                    DropdownMenuItem(value: 'max', child: Text('Max')),
                  ],
                  onChanged: (v) {
                    settings.update(() => settings.resolution = v ?? 'ultra');
                    toast(context, 'Camera quality applies next time the camera starts');
                  },
                ),
              ),
            ]),
            const SizedBox(height: 12),
            Text('JPEG quality: ${settings.quality}%', style: const TextStyle(fontSize: 12)),
            Slider(
              value: settings.quality.toDouble(),
              min: 50,
              max: 100,
              divisions: 10,
              label: '${settings.quality}%',
              onChanged: (v) => settings.update(() => settings.quality = v.round()),
            ),
            _title('Location'),
            SwitchListTile(
              contentPadding: EdgeInsets.zero,
              title: const Text('Fill from GPS'),
              subtitle: const Text('Road, town and province are updated automatically'),
              value: settings.autoLocation,
              onChanged: (v) => settings.update(() => settings.autoLocation = v),
            ),
            TextField(
              controller: _road,
              decoration: const InputDecoration(labelText: 'Road name', border: OutlineInputBorder(), isDense: true),
              onChanged: (v) => settings.update(() => settings.road = v),
            ),
            const SizedBox(height: 8),
            Row(children: [
              Expanded(
                child: TextField(
                  controller: _town,
                  decoration: const InputDecoration(labelText: 'Town / City', border: OutlineInputBorder(), isDense: true),
                  onChanged: (v) => settings.update(() => settings.town = v),
                ),
              ),
              const SizedBox(width: 8),
              Expanded(
                child: TextField(
                  controller: _prov,
                  decoration: const InputDecoration(labelText: 'Province', border: OutlineInputBorder(), isDense: true),
                  onChanged: (v) => settings.update(() => settings.province = v),
                ),
              ),
            ]),
            const SizedBox(height: 8),
            DropdownButtonFormField<String>(
              value: store.routes.any((r) => r.name == settings.route) ? settings.route : '',
              decoration: const InputDecoration(labelText: 'Route for new photos', border: OutlineInputBorder(), isDense: true),
              items: [
                const DropdownMenuItem(value: '', child: Text('— none —')),
                for (final r in store.routes) DropdownMenuItem(value: r.name, child: Text(r.name)),
                const DropdownMenuItem(value: '__new__', child: Text('+ Add new route')),
              ],
              onChanged: (v) async {
                if (v == '__new__') {
                  final n = await promptNewRoute(context);
                  if (n != null) settings.update(() => settings.route = n);
                  return;
                }
                settings.update(() => settings.route = v ?? '');
              },
            ),
            Align(
              alignment: Alignment.centerLeft,
              child: TextButton.icon(
                onPressed: () => Navigator.of(context).push(MaterialPageRoute(builder: (_) => const RoutesScreen())),
                icon: const Icon(Icons.route_outlined, size: 18),
                label: const Text('Manage routes'),
              ),
            ),
            _title('Time & date'),
            SwitchListTile(
              contentPadding: EdgeInsets.zero,
              title: const Text('Auto time (phone clock)'),
              value: settings.autoTime,
              onChanged: (v) => settings.update(() => settings.autoTime = v),
            ),
            if (!settings.autoTime)
              OutlinedButton.icon(
                icon: const Icon(Icons.schedule, size: 18),
                label: Text('Time: ${minsTo12(timeToMins(settings.manualTime))}'),
                onPressed: () async {
                  final t = await showTimePicker(context: context, initialTime: minsToTod(timeToMins(settings.manualTime)));
                  if (t != null) settings.update(() => settings.manualTime = '${two(t.hour)}:${two(t.minute)}');
                },
              ),
            SwitchListTile(
              contentPadding: EdgeInsets.zero,
              title: const Text('Auto date (today)'),
              value: settings.autoDate,
              onChanged: (v) => settings.update(() => settings.autoDate = v),
            ),
            if (!settings.autoDate)
              OutlinedButton.icon(
                icon: const Icon(Icons.event, size: 18),
                label: Text('Date: ${settings.manualDate.isEmpty ? fmtIso(DateTime.now()) : settings.manualDate}'),
                onPressed: () async {
                  final d = await showDatePicker(
                    context: context,
                    initialDate: settings.manualDate.isEmpty ? DateTime.now() : parseIso(settings.manualDate),
                    firstDate: DateTime(2015),
                    lastDate: DateTime(2100),
                  );
                  if (d != null) settings.update(() => settings.manualDate = fmtIso(d));
                },
              ),
            _title('Storage'),
            Card(
              margin: EdgeInsets.zero,
              child: ListTile(
                leading: const Icon(Icons.sd_storage_outlined),
                title: Text('${store.photos.length} photos • ${fmtBytes(_bytes)}'),
                subtitle: const Text('Stored privately on this phone (stamped + original)'),
              ),
            ),
            _title('Backup & Restore'),
            Card(
              margin: EdgeInsets.zero,
              child: Padding(
                padding: const EdgeInsets.all(14),
                child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  const Text('Save all photos + routes into one file (send it to Drive / WhatsApp / files). Restore it later or on a new phone.',
                      style: TextStyle(fontSize: 12)),
                  if (_bkBusy) ...[
                    const SizedBox(height: 10),
                    LinearProgressIndicator(value: _bkProgress == 0 ? null : _bkProgress),
                  ],
                  const SizedBox(height: 12),
                  Row(children: [
                    Expanded(child: FilledButton.icon(onPressed: _bkBusy ? null : _backup, icon: const Icon(Icons.upload_file, size: 18), label: const Text('Backup'))),
                    const SizedBox(width: 8),
                    Expanded(child: OutlinedButton.icon(onPressed: _bkBusy ? null : _restore, icon: const Icon(Icons.download, size: 18), label: const Text('Restore'))),
                  ]),
                ]),
              ),
            ),
            _title('App'),
            Card(
              margin: EdgeInsets.zero,
              child: Padding(
                padding: const EdgeInsets.all(14),
                child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  Text('Installed: $_version', style: const TextStyle(fontWeight: FontWeight.w800)),
                  const SizedBox(height: 4),
                  Text(_updMsg, style: TextStyle(color: (_upd?.newer ?? false) ? cs.primary : cs.onSurfaceVariant)),
                  if (_installing) ...[
                    const SizedBox(height: 10),
                    LinearProgressIndicator(value: _progress == 0 ? null : _progress),
                  ],
                  const SizedBox(height: 12),
                  Row(children: [
                    Expanded(
                      child: OutlinedButton.icon(
                        onPressed: (_checking || _installing) ? null : _check,
                        icon: const Icon(Icons.search),
                        label: const Text('Check'),
                      ),
                    ),
                    const SizedBox(width: 8),
                    Expanded(
                      child: FilledButton.icon(
                        onPressed: (_checking || _installing) ? null : _install,
                        icon: Icon((_upd?.newer ?? false) ? Icons.system_update : Icons.refresh),
                        label: Text((_upd?.newer ?? false) ? 'Update now' : 'Re-install'),
                      ),
                    ),
                  ]),
                ]),
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _title(String t) => Padding(
        padding: const EdgeInsets.only(top: 22, bottom: 8),
        child: Text(t.toUpperCase(), style: TextStyle(fontSize: 11, fontWeight: FontWeight.w800, letterSpacing: 1.2, color: Theme.of(context).colorScheme.primary)),
      );
}
