import 'dart:math';

import 'package:flutter/material.dart';

String two(int n) => n.toString().padLeft(2, '0');

String fmtTime12(DateTime d) => minsTo12(d.hour * 60 + d.minute);

String minsTo12(int mins) {
  mins = ((mins % 1440) + 1440) % 1440;
  final h = mins ~/ 60;
  final m = mins % 60;
  final ap = h >= 12 ? 'PM' : 'AM';
  final dh = h > 12 ? h - 12 : (h == 0 ? 12 : h);
  return '${two(dh)}:${two(m)} $ap';
}

/// "05:36 PM" or "17:36" -> minutes since midnight
int timeToMins(String t) {
  final m = RegExp(r'^\s*(\d{1,2}):(\d{2})\s*(AM|PM)?\s*$', caseSensitive: false).firstMatch(t);
  if (m == null) return 0;
  var h = int.parse(m.group(1)!);
  final mi = int.parse(m.group(2)!);
  final ap = (m.group(3) ?? '').toUpperCase();
  if (ap == 'PM' && h < 12) h += 12;
  if (ap == 'AM' && h == 12) h = 0;
  return h * 60 + mi;
}

String fmtIso(DateTime d) => '${d.year}-${two(d.month)}-${two(d.day)}';

DateTime parseIso(String s) {
  try {
    final p = s.split('-');
    return DateTime(int.parse(p[0]), int.parse(p[1]), int.parse(p[2]));
  } catch (_) {
    return DateTime.now();
  }
}

const _weekdays = ['Monday', 'Tuesday', 'Wednesday', 'Thursday', 'Friday', 'Saturday', 'Sunday'];

/// 19/12/2026 • Saturday
String fmtDateDisplay(DateTime d) => '${two(d.day)}/${two(d.month)}/${d.year} • ${_weekdays[d.weekday - 1]}';

int todToMins(TimeOfDay t) => t.hour * 60 + t.minute;

TimeOfDay minsToTod(int m) => TimeOfDay(hour: (m ~/ 60) % 24, minute: m % 60);

final _rng = Random();

List<String> randomTimes(int startMins, int endMins, int n) {
  var range = endMins - startMins;
  if (range <= 0) range += 1440;
  return List<String>.generate(n, (_) => minsTo12(startMins + _rng.nextInt(range + 1)));
}

String coordsText(double lat, double lon) =>
    '${lat.abs().toStringAsFixed(5)}° ${lat >= 0 ? 'N' : 'S'}, ${lon.abs().toStringAsFixed(5)}° ${lon >= 0 ? 'E' : 'W'}';

String fmtBytes(int b) {
  if (b < 1024) return '$b B';
  if (b < 1048576) return '${(b / 1024).toStringAsFixed(0)} KB';
  if (b < 1073741824) return '${(b / 1048576).toStringAsFixed(1)} MB';
  return '${(b / 1073741824).toStringAsFixed(2)} GB';
}

void toast(BuildContext context, String msg, {bool error = false}) {
  final m = ScaffoldMessenger.maybeOf(context);
  if (m == null) return;
  m.hideCurrentSnackBar();
  m.showSnackBar(SnackBar(
    content: Text(msg),
    behavior: SnackBarBehavior.floating,
    backgroundColor: error ? const Color(0xFFB3261E) : null,
    duration: Duration(milliseconds: error ? 4500 : 2500),
  ));
}
