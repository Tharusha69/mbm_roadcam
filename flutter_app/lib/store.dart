import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:flutter/foundation.dart';
import 'package:path_provider/path_provider.dart';
import 'package:share_plus/share_plus.dart';

import 'models.dart';

/// Photos + routes are kept on the phone: files in <app documents>/photos, metadata in roadcam_db.json
class Store extends ChangeNotifier {
  late Directory _base;
  late Directory _dir;
  final List<Photo> photos = [];
  final List<RouteItem> routes = [];
  int _nextId = 1;
  int _nextRouteId = 1;

  File get _dbFile => File('${_base.path}/roadcam_db.json');

  String path(String name) => '${_dir.path}/$name';

  Future<void> load() async {
    _base = await getApplicationDocumentsDirectory();
    _dir = Directory('${_base.path}/photos');
    if (!_dir.existsSync()) _dir.createSync(recursive: true);
    try {
      if (_dbFile.existsSync()) {
        final j = jsonDecode(await _dbFile.readAsString()) as Map<String, dynamic>;
        photos
          ..clear()
          ..addAll(((j['photos'] ?? []) as List).map((e) => Photo.fromJson(Map<String, dynamic>.from(e as Map))));
        routes
          ..clear()
          ..addAll(((j['routes'] ?? []) as List).map((e) => RouteItem.fromJson(Map<String, dynamic>.from(e as Map))));
        _nextId = ((j['nextId'] ?? 1) as num).toInt();
        _nextRouteId = ((j['nextRouteId'] ?? 1) as num).toInt();
      }
    } catch (e) {
      debugPrint('db load failed: $e');
    }
    for (final p in photos) {
      if (p.id >= _nextId) _nextId = p.id + 1;
    }
    for (final r in routes) {
      if (r.id >= _nextRouteId) _nextRouteId = r.id + 1;
    }
  }

  Future<void> _save() async {
    final data = jsonEncode({
      'photos': photos.map((e) => e.toJson()).toList(),
      'routes': routes.map((e) => e.toJson()).toList(),
      'nextId': _nextId,
      'nextRouteId': _nextRouteId,
    });
    final tmp = File('${_dbFile.path}.tmp');
    await tmp.writeAsString(data, flush: true);
    await tmp.rename(_dbFile.path);
  }

  Photo? byId(int id) {
    for (final p in photos) {
      if (p.id == id) return p;
    }
    return null;
  }

  Future<Photo> addPhoto({
    required Uint8List original,
    required Uint8List stamped,
    required String type,
    required String date,
    required String time,
    required String road,
    required String city,
    required String coords,
    required String route,
    required String device,
  }) async {
    final id = _nextId++;
    final stamp = DateTime.now().millisecondsSinceEpoch;
    final o = 'p${id}_o.jpg';
    final s = 'p${id}_s$stamp.jpg';
    await File(path(o)).writeAsBytes(original, flush: true);
    await File(path(s)).writeAsBytes(stamped, flush: true);
    final p = Photo(
      id: id,
      type: type,
      date: date,
      time: time,
      road: road,
      city: city,
      coords: coords,
      route: route,
      device: device,
      original: o,
      stamped: s,
      createdAt: stamp,
    );
    photos.add(p);
    await _save();
    notifyListeners();
    return p;
  }

  Future<void> replaceStamped(Photo p, Uint8List bytes) async {
    final old = p.stamped;
    final name = 'p${p.id}_s${DateTime.now().millisecondsSinceEpoch}.jpg';
    await File(path(name)).writeAsBytes(bytes, flush: true);
    p.stamped = name;
    try {
      File(path(old)).deleteSync();
    } catch (_) {}
  }

  Future<void> commit() async {
    await _save();
    notifyListeners();
  }

  /// Deletes BOTH the stamped and the original file of every photo.
  Future<void> deletePhotos(Iterable<int> ids) async {
    final set = ids.toSet();
    for (final p in photos.where((p) => set.contains(p.id))) {
      for (final n in [p.stamped, p.original]) {
        try {
          final f = File(path(n));
          if (f.existsSync()) f.deleteSync();
        } catch (_) {}
      }
    }
    photos.removeWhere((p) => set.contains(p.id));
    await _save();
    notifyListeners();
  }

  Future<bool> addRoute(String name) async {
    final n = name.trim().toUpperCase();
    if (n.isEmpty || routes.any((r) => r.name == n)) return false;
    routes.add(RouteItem(_nextRouteId++, n));
    routes.sort((a, b) => a.name.compareTo(b.name));
    await _save();
    notifyListeners();
    return true;
  }

  /// Renames a route and every photo that uses it. Returns an error text, or null when ok.
  Future<String?> renameRoute(int id, String newName) async {
    final n = newName.trim().toUpperCase();
    if (n.isEmpty) return 'Name is empty';
    final r = routes.where((e) => e.id == id).isEmpty ? null : routes.firstWhere((e) => e.id == id);
    if (r == null) return 'Route not found';
    if (n == r.name) return null;
    if (routes.any((e) => e.name == n)) return 'Route already exists';
    final old = r.name;
    r.name = n;
    for (final p in photos) {
      if (p.route == old) p.route = n;
    }
    routes.sort((a, b) => a.name.compareTo(b.name));
    await _save();
    notifyListeners();
    return null;
  }

  Future<void> deleteRoute(int id) async {
    routes.removeWhere((r) => r.id == id);
    await _save();
    notifyListeners();
  }

  // ───────────────────────── backup / restore ─────────────────────────
  // One file (.rcbak):  "RCBAK1\n" then entries [u16 nameLen][name][u64 size][bytes]
  // first entry is "db.json", the others are the photo files.
  static const _magic = 'RCBAK1\n';

  Future<File> createBackup({void Function(double)? onProgress}) async {
    final tmp = await getTemporaryDirectory();
    final n = DateTime.now();
    String two(int v) => v.toString().padLeft(2, '0');
    final out = File('${tmp.path}/RoadCam_backup_${n.year}${two(n.month)}${two(n.day)}_${two(n.hour)}${two(n.minute)}.rcbak');
    if (out.existsSync()) out.deleteSync();
    final sink = out.openWrite();
    try {
      sink.add(utf8.encode(_magic));
      Future<void> head(String name, int size) async {
        final nb = utf8.encode(name);
        final h = ByteData(2)..setUint16(0, nb.length);
        final l = ByteData(8)..setUint64(0, size);
        sink.add(h.buffer.asUint8List());
        sink.add(nb);
        sink.add(l.buffer.asUint8List());
      }

      final db = utf8.encode(jsonEncode({
        'photos': photos.map((e) => e.toJson()).toList(),
        'routes': routes.map((e) => e.toJson()).toList(),
      }));
      await head('db.json', db.length);
      sink.add(db);

      final names = <String>{};
      for (final p in photos) {
        names..add(p.original)..add(p.stamped);
      }
      var done = 0;
      for (final name in names) {
        final f = File(path(name));
        if (name.isEmpty || !f.existsSync()) continue;
        await head(name, await f.length());
        await sink.addStream(f.openRead());
        done++;
        onProgress?.call(done / names.length);
      }
      await sink.flush();
    } finally {
      await sink.close();
    }
    return out;
  }

  Future<void> shareBackup(File f) async {
    await Share.shareXFiles([XFile(f.path, mimeType: 'application/octet-stream')], text: 'Road Cam backup');
  }

  /// Merges a backup into the current album. Returns how many photos were added.
  Future<int> restoreBackup(String file, {void Function(double)? onProgress}) async {
    final raf = await File(file).open();
    final work = Directory('${_base.path}/restore_tmp');
    if (work.existsSync()) work.deleteSync(recursive: true);
    work.createSync(recursive: true);
    Map<String, dynamic>? db;
    try {
      final total = await raf.length();
      final m = await raf.read(_magic.length);
      if (utf8.decode(m, allowMalformed: true) != _magic) throw 'This is not a Road Cam backup file';
      while (await raf.position() < total) {
        final h = await raf.read(2);
        if (h.length < 2) break;
        final nl = ByteData.sublistView(Uint8List.fromList(h)).getUint16(0);
        final name = utf8.decode(await raf.read(nl));
        final sz = ByteData.sublistView(Uint8List.fromList(await raf.read(8))).getUint64(0);
        if (name == 'db.json') {
          db = jsonDecode(utf8.decode(await raf.read(sz))) as Map<String, dynamic>;
        } else {
          final safe = name.split('/').last.split('\\').last;
          final out = File('${work.path}/$safe').openWrite();
          var left = sz;
          while (left > 0) {
            final chunk = await raf.read(left > 1048576 ? 1048576 : left);
            if (chunk.isEmpty) break;
            out.add(chunk);
            left -= chunk.length;
          }
          await out.close();
        }
        onProgress?.call(total == 0 ? 1 : (await raf.position()) / total);
      }
    } finally {
      await raf.close();
    }
    if (db == null) {
      work.deleteSync(recursive: true);
      throw 'Backup file is damaged (no data found)';
    }

    for (final e in (db['routes'] ?? []) as List) {
      final nm = ((e as Map)['name'] ?? '').toString().trim().toUpperCase();
      if (nm.isNotEmpty && !routes.any((r) => r.name == nm)) routes.add(RouteItem(_nextRouteId++, nm));
    }
    routes.sort((a, b) => a.name.compareTo(b.name));

    var added = 0;
    for (final e in (db['photos'] ?? []) as List) {
      final bp = Photo.fromJson(Map<String, dynamic>.from(e as Map));
      final dup = photos.any((p) => p.createdAt == bp.createdAt && p.date == bp.date && p.time == bp.time && p.coords == bp.coords);
      if (dup) continue;
      final so = File('${work.path}/${bp.original.split('/').last}');
      final ss = File('${work.path}/${bp.stamped.split('/').last}');
      if (!so.existsSync() && !ss.existsSync()) continue;
      final id = _nextId++;
      final o = 'p${id}_o.jpg';
      final s = 'p${id}_s${bp.createdAt}.jpg';
      if (so.existsSync()) {
        await so.copy(path(o));
      } else {
        await ss.copy(path(o));
      }
      if (ss.existsSync()) {
        await ss.copy(path(s));
      } else {
        await so.copy(path(s));
      }
      bp
        ..id = id
        ..original = o
        ..stamped = s;
      photos.add(bp);
      added++;
    }
    work.deleteSync(recursive: true);
    await _save();
    notifyListeners();
    return added;
  }

  Future<int> usedBytes() async {
    var total = 0;
    try {
      for (final f in _dir.listSync()) {
        if (f is File) total += f.lengthSync();
      }
    } catch (_) {}
    return total;
  }
}

final store = Store();
