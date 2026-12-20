import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:flutter/foundation.dart';
import 'package:path_provider/path_provider.dart';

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

  Future<void> deleteRoute(int id) async {
    routes.removeWhere((r) => r.id == id);
    await _save();
    notifyListeners();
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
