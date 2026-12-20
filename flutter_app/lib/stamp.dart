import 'dart:io';
import 'dart:math' as math;
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter_image_compress/flutter_image_compress.dart';

/// What is printed in the bar at the bottom of the photo
class StampData {
  final String time;
  final String date;
  final String road;
  final String city;
  final String coords;
  final String device;
  final Color color;

  const StampData({
    required this.time,
    required this.date,
    required this.road,
    required this.city,
    required this.coords,
    required this.device,
    required this.color,
  });
}

class RenderResult {
  final Uint8List original; // photo without the stamp
  final Uint8List stamped; // photo with the stamp
  RenderResult(this.original, this.stamped);
}

/// Decodes [srcPath] ONCE and produces the stamped JPEG (and the un-stamped original when [withOriginal]).
/// [aspect] = width/height to centre-crop to (null = keep the picture as it is).
Future<RenderResult> renderPair(
  String srcPath, {
  required StampData stamp,
  double? aspect,
  int quality = 90,
  int maxSide = 3200,
  bool withOriginal = true,
}) async {
  final srcBytes = await File(srcPath).readAsBytes();
  final codec = await ui.instantiateImageCodec(srcBytes);
  final frame = await codec.getNextFrame();
  final img = frame.image;
  try {
    final stamped = await _encode(img, aspect, stamp, quality, maxSide);
    Uint8List original;
    if (!withOriginal) {
      original = Uint8List(0);
    } else if (aspect == null) {
      original = srcBytes; // untouched file
    } else {
      original = await _encode(img, aspect, null, 95, 100000);
    }
    return RenderResult(original, stamped);
  } finally {
    img.dispose();
    codec.dispose();
  }
}

/// Stamped JPEG only
Future<Uint8List> renderStamped(String srcPath, StampData stamp, {double? aspect, int quality = 90, int maxSide = 3200}) async {
  final r = await renderPair(srcPath, stamp: stamp, aspect: aspect, quality: quality, maxSide: maxSide, withOriginal: false);
  return r.stamped;
}

Future<Uint8List> _encode(ui.Image img, double? aspect, StampData? stamp, int quality, int maxSide) async {
  final sw = img.width.toDouble();
  final sh = img.height.toDouble();
  var cx = 0.0, cy = 0.0, cw = sw, ch = sh;
  if (aspect != null) {
    final cur = sw / sh;
    if (cur > aspect) {
      cw = sh * aspect;
      cx = (sw - cw) / 2;
    } else if (cur < aspect) {
      ch = sw / aspect;
      cy = (sh - ch) / 2;
    }
  }
  var scale = 1.0;
  final longest = math.max(cw, ch);
  if (longest > maxSide) scale = maxSide / longest;
  final tw = math.max(1, (cw * scale).round());
  final th = math.max(1, (ch * scale).round());

  final rec = ui.PictureRecorder();
  final canvas = Canvas(rec, Rect.fromLTWH(0, 0, tw.toDouble(), th.toDouble()));
  canvas.drawImageRect(
    img,
    Rect.fromLTWH(cx, cy, cw, ch),
    Rect.fromLTWH(0, 0, tw.toDouble(), th.toDouble()),
    Paint()..filterQuality = FilterQuality.high,
  );
  if (stamp != null) _drawOverlay(canvas, tw.toDouble(), th.toDouble(), stamp);

  final pic = rec.endRecording();
  final out = await pic.toImage(tw, th);
  final bd = await out.toByteData(format: ui.ImageByteFormat.png);
  out.dispose();
  pic.dispose();
  if (bd == null) throw Exception('Could not encode image');
  final png = bd.buffer.asUint8List();
  return FlutterImageCompress.compressWithList(
    png,
    quality: quality,
    format: CompressFormat.jpeg,
    minWidth: 20000,
    minHeight: 20000,
  );
}

double _text(Canvas c, String s, double x, double baseline, double size, FontWeight w, Color col, {bool right = false}) {
  final tp = TextPainter(
    text: TextSpan(text: s, style: TextStyle(fontSize: size, fontWeight: w, color: col)),
    textDirection: TextDirection.ltr,
    maxLines: 1,
  )..layout();
  final dy = tp.computeDistanceToActualBaseline(TextBaseline.alphabetic);
  tp.paint(c, Offset(right ? x - tp.width : x, baseline - dy));
  return tp.width;
}

double _measure(String s, double size, FontWeight w) {
  final tp = TextPainter(
    text: TextSpan(text: s, style: TextStyle(fontSize: size, fontWeight: w)),
    textDirection: TextDirection.ltr,
    maxLines: 1,
  )..layout();
  return tp.width;
}

void _drawOverlay(Canvas c, double tw, double th, StampData d) {
  final col = d.color;
  final bh = tw > th ? th * 0.13 : th * 0.09;
  final m = tw * 0.025;
  final by = th - bh - m;
  final bw = tw - m * 2;
  final p = tw * 0.03;
  final rect = RRect.fromRectAndRadius(Rect.fromLTWH(m, by, bw, bh), Radius.circular(tw * 0.013));

  c.drawRRect(rect, Paint()..color = const Color(0xB8000000)); // black @ 72%
  c.drawRRect(
    rect,
    Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = math.max(1.0, tw * 0.001)
      ..color = col.withOpacity(0.27),
  );

  final dot = bh * 0.12;
  c.drawCircle(Offset(m + p, by + bh * 0.35), dot, Paint()..color = col);

  const white = Color(0xFFFFFFFF);
  _text(c, d.time, m + p + dot * 2, by + bh * 0.48, bh * 0.38, FontWeight.w800, white);
  _text(c, d.date, m + p + dot * 2, by + bh * 0.8, bh * 0.17, FontWeight.w400, white.withOpacity(0.65));

  final road = (d.road.isEmpty ? 'UNKNOWN ROAD' : d.road).toUpperCase();
  var fs = bh * 0.22;
  if (_measure(road, fs, FontWeight.w700) > bw * 0.48) fs = bh * 0.17;
  final rx = tw - m - p;
  _text(c, road, rx, by + bh * 0.42, fs, FontWeight.w700, col, right: true);
  _text(c, d.city, rx, by + bh * 0.65, bh * 0.16, FontWeight.w400, white.withOpacity(0.6), right: true);
  _text(c, d.coords, rx, by + bh * 0.88, bh * 0.13, FontWeight.w400, white.withOpacity(0.35), right: true);

  final wm = tw * 0.016;
  _text(c, '● ${d.device}', m, m + wm * 1.2, wm, FontWeight.w600, white.withOpacity(0.35));
}
