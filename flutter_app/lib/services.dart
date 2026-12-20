import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:flutter/foundation.dart';
import 'package:gal/gal.dart';
import 'package:http/http.dart' as http;
import 'package:path_provider/path_provider.dart';
import 'package:share_plus/share_plus.dart';

import 'models.dart';
import 'settings.dart';
import 'stamp.dart';
import 'store.dart';
import 'util.dart';

/// Latest GPS information (shared between the camera and the bulk screen)
class LiveGps {
  static String coords = '0.00000° N, 0.00000° E';
  static double? lat;
  static double? lon;
}

class GeoName {
  final String road, town, province;
  GeoName(this.road, this.town, this.province);
}

Future<GeoName?> reverseGeocode(double lat, double lon) async {
  try {
    final uri = Uri.parse('https://nominatim.openstreetmap.org/reverse?format=jsonv2&accept-language=en&zoom=18&lat=$lat&lon=$lon');
    final r = await http.get(uri, headers: {'User-Agent': 'ProRoadCam/1.0'}).timeout(const Duration(seconds: 12));
    if (r.statusCode != 200) return null;
    final j = jsonDecode(r.body) as Map<String, dynamic>;
    final a = Map<String, dynamic>.from((j['address'] ?? {}) as Map);
    String pick(List<String> keys) {
      for (final k in keys) {
        final v = a[k];
        if (v is String && v.trim().isNotEmpty) return v;
      }
      return '';
    }

    return GeoName(
      pick(['road', 'pedestrian', 'residential', 'path', 'neighbourhood', 'suburb']),
      pick(['city', 'town', 'village', 'suburb', 'county']),
      pick(['state', 'province', 'state_district', 'region']),
    );
  } catch (e) {
    debugPrint('reverse geocode failed: $e');
    return null;
  }
}

StampData stampFor({
  required String time,
  required String date, // ISO
  required String road,
  required String city,
  required String coords,
  required String device,
}) =>
    StampData(
      time: time,
      date: fmtDateDisplay(parseIso(date)),
      road: road,
      city: city,
      coords: coords,
      device: device,
      color: settings.stampColor,
    );

/// Current time/date according to the settings (auto = clock, otherwise manual values)
String settingsTime([DateTime? now]) {
  now ??= DateTime.now();
  if (settings.autoTime) return fmtTime12(now);
  return minsTo12(timeToMins(settings.manualTime));
}

String settingsDateIso([DateTime? now]) {
  now ??= DateTime.now();
  if (settings.autoDate || settings.manualDate.isEmpty) return fmtIso(now);
  return settings.manualDate;
}

/// Stamp a picture file and keep both versions in the album.
Future<Photo> savePhotoToAlbum(
  String srcPath, {
  required String type,
  required String date,
  required String time,
  required String road,
  required String city,
  required String coords,
  required String route,
  required String device,
  double? aspect,
}) async {
  final r = await renderPair(
    srcPath,
    stamp: stampFor(time: time, date: date, road: road, city: city, coords: coords, device: device),
    aspect: aspect,
    quality: settings.quality,
  );
  return store.addPhoto(
    original: r.original,
    stamped: r.stamped,
    type: type,
    date: date,
    time: time,
    road: road,
    city: city,
    coords: coords,
    route: route,
    device: device,
  );
}

Future<void> saveBytesToGallery(Uint8List bytes) async {
  if (!await Gal.hasAccess()) {
    final ok = await Gal.requestAccess();
    if (!ok) throw Exception('Gallery permission denied');
  }
  await Gal.putImageBytes(bytes, album: 'RoadCam');
}

Future<void> savePathToGallery(String path) async {
  if (!await Gal.hasAccess()) {
    final ok = await Gal.requestAccess();
    if (!ok) throw Exception('Gallery permission denied');
  }
  await Gal.putImage(path, album: 'RoadCam');
}

String friendlyName(Photo p) =>
    'RoadCam_${p.date}_${p.time.replaceAll(RegExp(r'[: ]'), '-')}_${p.id}.jpg'.replaceAll(RegExp(r'[^\w.\-]'), '_');

/// Save photos from the album into the phone gallery (Pictures/RoadCam). Returns how many were saved.
Future<int> savePhotosToGallery(List<Photo> list) async {
  var n = 0;
  for (final p in list) {
    await savePathToGallery(store.path(p.stamped));
    n++;
  }
  return n;
}

Future<void> sharePhotos(List<Photo> list) async {
  final tmp = await getTemporaryDirectory();
  final dir = Directory('${tmp.path}/share');
  if (dir.existsSync()) dir.deleteSync(recursive: true);
  dir.createSync(recursive: true);
  final files = <XFile>[];
  for (final p in list) {
    final dst = '${dir.path}/${friendlyName(p)}';
    await File(store.path(p.stamped)).copy(dst);
    files.add(XFile(dst, mimeType: 'image/jpeg'));
  }
  await Share.shareXFiles(files, text: 'Pro Road Cam');
}

Future<void> shareBytes(List<Uint8List> list, List<String> names) async {
  final tmp = await getTemporaryDirectory();
  final dir = Directory('${tmp.path}/share');
  if (dir.existsSync()) dir.deleteSync(recursive: true);
  dir.createSync(recursive: true);
  final files = <XFile>[];
  for (var i = 0; i < list.length; i++) {
    final dst = '${dir.path}/${names[i]}';
    await File(dst).writeAsBytes(list[i]);
    files.add(XFile(dst, mimeType: 'image/jpeg'));
  }
  await Share.shareXFiles(files, text: 'Pro Road Cam');
}

/// Re-draw the stamp of [p] from its original file using the values currently stored in [p].
Future<void> restampPhoto(Photo p) async {
  final bytes = await renderStamped(
    store.path(p.original),
    stampFor(time: p.time, date: p.date, road: p.road, city: p.city, coords: p.coords, device: p.device),
    quality: settings.quality,
  );
  await store.replaceStamped(p, bytes);
}
