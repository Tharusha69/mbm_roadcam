import 'dart:async';

import 'package:camera/camera.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:geolocator/geolocator.dart';

import '../services.dart';
import '../settings.dart';
import '../store.dart';
import '../updater.dart';
import '../util.dart';
import 'album_screen.dart';
import 'bulk_screen.dart';
import 'preview_screen.dart';
import 'settings_screen.dart';

class CameraScreen extends StatefulWidget {
  const CameraScreen({super.key});

  @override
  State<CameraScreen> createState() => _CameraScreenState();
}

class _CameraScreenState extends State<CameraScreen> with WidgetsBindingObserver {
  CameraController? _cam;
  String? _error;
  bool _starting = false;
  bool _busy = false;
  bool _torch = false;
  bool _front = false;
  double _zoom = 1, _baseZoom = 1, _minZoom = 1, _maxZoom = 1;
  int _count = 0; // self-timer countdown on screen
  bool _cancelCount = false;

  Timer? _clock;
  DateTime _now = DateTime.now();

  StreamSubscription<Position>? _gpsSub;
  String _gpsState = 'Searching…';
  Position? _lastGeoPos;
  DateTime _lastGeoAt = DateTime.fromMillisecondsSinceEpoch(0);
  bool _geoBusy = false;

  bool _updateAvailable = false;

  ResolutionPreset get _preset {
    switch (settings.resolution) {
      case 'high':
        return ResolutionPreset.veryHigh;
      case 'max':
        return ResolutionPreset.max;
      default:
        return ResolutionPreset.ultraHigh;
    }
  }

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _clock = Timer.periodic(const Duration(seconds: 1), (_) {
      if (mounted) setState(() => _now = DateTime.now());
    });
    _initCamera();
    _initGps();
    _checkUpdate();
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _clock?.cancel();
    _gpsSub?.cancel();
    _cam?.dispose();
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.inactive || state == AppLifecycleState.paused) {
      final c = _cam;
      if (c != null) {
        _cam = null;
        _torch = false;
        c.dispose();
        if (mounted) setState(() {});
      }
    } else if (state == AppLifecycleState.resumed) {
      if (_cam == null) _initCamera();
    }
  }

  Future<void> _checkUpdate() async {
    final u = await Updater.checkQuiet();
    if (u != null && u.newer && mounted) setState(() => _updateAvailable = true);
  }

  // ───────────────────────── camera ─────────────────────────
  Future<void> _initCamera() async {
    if (_starting) return;
    _starting = true;
    try {
      final cams = await availableCameras();
      if (cams.isEmpty) throw CameraException('none', 'No camera found on this device');
      final want = _front ? CameraLensDirection.front : CameraLensDirection.back;
      final back = cams.firstWhere((c) => c.lensDirection == want, orElse: () => cams.first);
      final c = CameraController(back, _preset, enableAudio: false, imageFormatGroup: ImageFormatGroup.jpeg);
      await c.initialize();
      try {
        await c.setFlashMode(FlashMode.off);
      } catch (_) {}
      if (!mounted) {
        await c.dispose();
        return;
      }
      try {
        _minZoom = await c.getMinZoomLevel();
        _maxZoom = await c.getMaxZoomLevel();
      } catch (_) {
        _minZoom = 1;
        _maxZoom = 1;
      }
      setState(() {
        _cam = c;
        _error = null;
        _torch = false;
        _zoom = _minZoom;
      });
    } on CameraException catch (e) {
      if (mounted) {
        setState(() => _error = e.code.contains('Denied') ? 'Camera permission denied.\nAllow it in the app settings.' : 'Camera error: ${e.description ?? e.code}');
      }
    } catch (e) {
      if (mounted) setState(() => _error = 'Camera error: $e');
    } finally {
      _starting = false;
    }
  }

  Future<void> _toggleTorch() async {
    final c = _cam;
    if (c == null) return;
    try {
      await c.setFlashMode(_torch ? FlashMode.off : FlashMode.torch);
      setState(() => _torch = !_torch);
    } catch (_) {
      if (mounted) toast(context, 'Flash not available', error: true);
    }
  }

  Future<void> _switchCamera() async {
    if (_busy || _starting || _count > 0) return;
    final old = _cam;
    setState(() {
      _cam = null;
      _front = !_front;
      _torch = false;
    });
    await old?.dispose();
    await _initCamera();
  }

  void _cycleTimer() {
    const order = [0, 3, 5, 10];
    final next = order[(order.indexOf(settings.timer) + 1) % order.length];
    settings.update(() => settings.timer = next);
  }

  /// Shutter button: starts the self-timer (if set) or takes the photo; tap again to cancel the countdown.
  Future<void> _onShutter() async {
    if (_busy) return;
    if (_count > 0) {
      _cancelCount = true;
      return;
    }
    final t = settings.timer;
    if (t > 0) {
      _cancelCount = false;
      for (var i = t; i > 0; i--) {
        if (!mounted || _cancelCount) break;
        setState(() => _count = i);
        HapticFeedback.selectionClick();
        await Future.delayed(const Duration(seconds: 1));
      }
      final cancelled = _cancelCount;
      if (mounted) setState(() => _count = 0);
      if (cancelled || !mounted) return;
    }
    await _capture();
  }

  Future<void> _capture() async {
    final c = _cam;
    if (c == null || _busy || !c.value.isInitialized) return;
    setState(() => _busy = true);
    HapticFeedback.mediumImpact();
    try {
      final shot = await c.takePicture();
      final now = DateTime.now();
      final photo = await savePhotoToAlbum(
        shot.path,
        type: settings.photoType,
        date: settingsDateIso(now),
        time: settingsTime(now),
        road: settings.road,
        city: settings.city,
        coords: LiveGps.coords,
        route: settings.route,
        device: settings.device,
        aspect: settings.aspectRatio,
      );
      if (!mounted) return;
      setState(() => _busy = false);
      await Navigator.of(context).push(MaterialPageRoute(builder: (_) => PreviewScreen(photoId: photo.id)));
    } catch (e) {
      if (mounted) toast(context, 'Capture failed: $e', error: true);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  // ───────────────────────── GPS ─────────────────────────
  Future<void> _initGps() async {
    try {
      if (!await Geolocator.isLocationServiceEnabled()) {
        if (mounted) setState(() => _gpsState = 'GPS off');
        return;
      }
      var perm = await Geolocator.checkPermission();
      if (perm == LocationPermission.denied) perm = await Geolocator.requestPermission();
      if (perm == LocationPermission.denied || perm == LocationPermission.deniedForever) {
        if (mounted) setState(() => _gpsState = 'GPS denied');
        return;
      }
      try {
        final last = await Geolocator.getLastKnownPosition();
        if (last != null) _onPos(last);
      } catch (_) {}
      _gpsSub = Geolocator.getPositionStream(
        locationSettings: const LocationSettings(accuracy: LocationAccuracy.high, distanceFilter: 5),
      ).listen(_onPos, onError: (_) {
        if (mounted) setState(() => _gpsState = 'Signal weak');
      });
    } catch (_) {
      if (mounted) setState(() => _gpsState = 'GPS unavailable');
    }
  }

  void _onPos(Position p) {
    LiveGps.lat = p.latitude;
    LiveGps.lon = p.longitude;
    LiveGps.coords = coordsText(p.latitude, p.longitude);
    if (mounted) setState(() => _gpsState = 'GPS ±${p.accuracy.round()}m');
    _maybeGeocode(p);
  }

  Future<void> _maybeGeocode(Position p) async {
    if (!settings.autoLocation || _geoBusy) return;
    final moved = _lastGeoPos == null ? 99999.0 : Geolocator.distanceBetween(_lastGeoPos!.latitude, _lastGeoPos!.longitude, p.latitude, p.longitude);
    final age = DateTime.now().difference(_lastGeoAt);
    if (_lastGeoPos != null && moved < 150 && age < const Duration(minutes: 3)) return;
    _geoBusy = true;
    try {
      final g = await reverseGeocode(p.latitude, p.longitude);
      if (g != null) {
        _lastGeoPos = p;
        _lastGeoAt = DateTime.now();
        if (settings.autoLocation) {
          settings.update(() {
            if (g.road.isNotEmpty) settings.road = g.road;
            if (g.town.isNotEmpty) settings.town = g.town;
            if (g.province.isNotEmpty) settings.province = g.province;
          });
        }
      }
    } finally {
      _geoBusy = false;
    }
  }

  // ───────────────────────── UI ─────────────────────────
  @override
  Widget build(BuildContext context) {
    return AnnotatedRegion<SystemUiOverlayStyle>(
      value: SystemUiOverlayStyle.light.copyWith(statusBarColor: Colors.transparent, systemNavigationBarColor: const Color(0xFF0B0B0B)),
      child: Scaffold(
        backgroundColor: const Color(0xFF050505),
        body: SafeArea(
          child: AnimatedBuilder(
            animation: settings,
            builder: (context, _) => Column(
              children: [
                _topBar(context),
                Expanded(child: _viewfinder(context)),
                _bottomBar(context),
              ],
            ),
          ),
        ),
      ),
    );
  }

  Widget _topBar(BuildContext context) {
    final accent = settings.accentFor(Brightness.dark);
    return Padding(
      padding: const EdgeInsets.fromLTRB(12, 6, 8, 6),
      child: Row(
        children: [
          Expanded(
            child: Wrap(
              spacing: 6,
              runSpacing: 4,
              crossAxisAlignment: WrapCrossAlignment.center,
              children: [
                _chip(Icons.smartphone, settings.device, Colors.white70),
                _chip(Icons.gps_fixed, _gpsState, _gpsState.startsWith('GPS ±') ? accent : Colors.orangeAccent),
                if (_updateAvailable)
                  GestureDetector(
                    onTap: () => Navigator.of(context).push(MaterialPageRoute(builder: (_) => const SettingsScreen())),
                    child: _chip(Icons.system_update, 'Update', accent, filled: true),
                  ),
              ],
            ),
          ),
          IconButton(
            tooltip: 'Settings',
            icon: const Icon(Icons.settings_outlined, color: Colors.white),
            onPressed: () => Navigator.of(context).push(MaterialPageRoute(builder: (_) => const SettingsScreen())),
          ),
        ],
      ),
    );
  }

  Widget _chip(IconData icon, String text, Color color, {bool filled = false}) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 5),
      decoration: BoxDecoration(
        color: filled ? color : Colors.white10,
        borderRadius: BorderRadius.circular(20),
      ),
      child: Row(mainAxisSize: MainAxisSize.min, children: [
        Icon(icon, size: 13, color: filled ? Colors.black : color),
        const SizedBox(width: 5),
        Text(text, style: TextStyle(fontSize: 11, fontWeight: FontWeight.w700, color: filled ? Colors.black : Colors.white70)),
      ]),
    );
  }

  Widget _viewfinder(BuildContext context) {
    final c = _cam;
    final ratio = settings.aspectRatio;
    Widget inner;
    if (_error != null) {
      inner = Center(
        child: Padding(
          padding: const EdgeInsets.all(24),
          child: Column(mainAxisSize: MainAxisSize.min, children: [
            const Icon(Icons.no_photography_outlined, size: 48, color: Colors.white38),
            const SizedBox(height: 12),
            Text(_error!, textAlign: TextAlign.center, style: const TextStyle(color: Colors.white70)),
            const SizedBox(height: 14),
            FilledButton.tonal(onPressed: _initCamera, child: const Text('Try again')),
            const SizedBox(height: 8),
            TextButton(onPressed: Geolocator.openAppSettings, child: const Text('Open app settings')),
            const SizedBox(height: 8),
            const Text('You can still stamp existing photos with Bulk.', style: TextStyle(color: Colors.white38, fontSize: 12)),
          ]),
        ),
      );
    } else if (c == null || !c.value.isInitialized) {
      inner = const Center(child: CircularProgressIndicator());
    } else {
      // portrait preview: the camera preview has aspect (height/width) = value.aspectRatio
      inner = ClipRect(
        child: FittedBox(
          fit: BoxFit.cover,
          child: SizedBox(width: 100, height: 100 * c.value.aspectRatio, child: CameraPreview(c)),
        ),
      );
    }

    return Center(
      child: AspectRatio(
        aspectRatio: ratio,
        child: ClipRRect(
          borderRadius: BorderRadius.circular(16),
          child: Stack(
            fit: StackFit.expand,
            children: [
              GestureDetector(
                behavior: HitTestBehavior.opaque,
                onScaleStart: (_) => _baseZoom = _zoom,
                onScaleUpdate: (d) {
                  final cam = _cam;
                  if (cam == null || _maxZoom <= _minZoom) return;
                  final z = (_baseZoom * d.scale).clamp(_minZoom, _maxZoom).toDouble();
                  if ((z - _zoom).abs() < 0.02) return;
                  setState(() => _zoom = z);
                  cam.setZoomLevel(z).catchError((_) {});
                },
                child: Container(color: Colors.black, child: inner),
              ),
              if (settings.grid) IgnorePointer(child: CustomPaint(painter: _GridPainter())),
              if (_zoom > _minZoom + 0.05)
                Positioned(
                  top: 8,
                  left: 0,
                  right: 0,
                  child: Center(
                    child: Container(
                      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
                      decoration: BoxDecoration(color: Colors.black54, borderRadius: BorderRadius.circular(14)),
                      child: Text('${(_zoom / _minZoom).toStringAsFixed(1)}x', style: const TextStyle(color: Colors.white, fontSize: 12, fontWeight: FontWeight.w700)),
                    ),
                  ),
                ),
              if (_count > 0)
                IgnorePointer(
                  child: Center(child: Text('$_count', style: const TextStyle(color: Colors.white, fontSize: 96, fontWeight: FontWeight.w900, shadows: [Shadow(blurRadius: 12, color: Colors.black87)]))),
                ),
              Positioned(left: 8, right: 8, bottom: 8, child: IgnorePointer(child: _stampPreview())),
              if (_busy) const ColoredBox(color: Colors.black54, child: Center(child: CircularProgressIndicator())),
            ],
          ),
        ),
      ),
    );
  }

  Widget _stampPreview() {
    final col = settings.stampColor;
    final time = settings.autoTime ? fmtTime12(_now) : minsTo12(timeToMins(settings.manualTime));
    final date = fmtDateDisplay(parseIso(settingsDateIso(_now)));
    final road = (settings.road.isEmpty ? 'UNKNOWN ROAD' : settings.road).toUpperCase();
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 9),
      decoration: BoxDecoration(
        color: Colors.black.withOpacity(0.72),
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: col.withOpacity(0.27)),
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.end,
        children: [
          Container(width: 8, height: 8, decoration: BoxDecoration(color: col, shape: BoxShape.circle)),
          const SizedBox(width: 8),
          Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            mainAxisSize: MainAxisSize.min,
            children: [
              Text(time, style: const TextStyle(color: Colors.white, fontWeight: FontWeight.w800, fontSize: 20, height: 1.1)),
              Text(date, style: const TextStyle(color: Colors.white60, fontSize: 9)),
            ],
          ),
          const SizedBox(width: 10),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.end,
              mainAxisSize: MainAxisSize.min,
              children: [
                Text(road, maxLines: 1, overflow: TextOverflow.ellipsis, style: TextStyle(color: col, fontWeight: FontWeight.w700, fontSize: 12)),
                Text(settings.city, maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(color: Colors.white60, fontSize: 10)),
                Text(LiveGps.coords, maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(color: Colors.white38, fontSize: 8)),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _miniButton(IconData icon, bool active, Color accent, VoidCallback onTap, {String? label}) {
    final fg = active ? Colors.black : Colors.white70;
    return InkWell(
      borderRadius: BorderRadius.circular(20),
      onTap: onTap,
      child: Container(
        padding: EdgeInsets.symmetric(horizontal: label == null ? 8 : 10, vertical: 8),
        decoration: BoxDecoration(color: active ? accent : Colors.white10, borderRadius: BorderRadius.circular(20)),
        child: Row(mainAxisSize: MainAxisSize.min, children: [
          Icon(icon, size: 18, color: fg),
          if (label != null) ...[
            const SizedBox(width: 4),
            Text(label, style: TextStyle(color: fg, fontSize: 12, fontWeight: FontWeight.w800)),
          ],
        ]),
      ),
    );
  }

  Widget _bottomBar(BuildContext context) {
    final accent = settings.accentFor(Brightness.dark);
    return Container(
      padding: const EdgeInsets.fromLTRB(16, 8, 16, 14),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Row(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              _typeButton('poster', Icons.photo_camera_back_outlined, 'Poster', accent),
              const SizedBox(width: 8),
              _typeButton('self', Icons.person_outline, 'Self', accent),
              const SizedBox(width: 8),
              _miniButton(_torch ? Icons.flash_on : Icons.flash_off, _torch, accent, _toggleTorch),
            ],
          ),
          const SizedBox(height: 8),
          Row(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              _miniButton(Icons.grid_3x3, settings.grid, accent, () => settings.update(() => settings.grid = !settings.grid)),
              const SizedBox(width: 10),
              _miniButton(Icons.timer_outlined, settings.timer > 0, accent, _cycleTimer, label: settings.timer > 0 ? '${settings.timer}s' : null),
              const SizedBox(width: 10),
              _miniButton(Icons.cameraswitch_outlined, _front, accent, _switchCamera),
            ],
          ),
          const SizedBox(height: 12),
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              _sideButton(Icons.collections_outlined, 'Bulk', () => Navigator.of(context).push(MaterialPageRoute(builder: (_) => const BulkScreen()))),
              GestureDetector(
                onTap: _onShutter,
                child: Container(
                  width: 78,
                  height: 78,
                  padding: const EdgeInsets.all(5),
                  decoration: BoxDecoration(shape: BoxShape.circle, border: Border.all(color: accent, width: 3)),
                  child: Container(decoration: BoxDecoration(shape: BoxShape.circle, color: _busy ? Colors.white38 : Colors.white)),
                ),
              ),
              AnimatedBuilder(
                animation: store,
                builder: (_, __) => _sideButton(
                  Icons.photo_library_outlined,
                  'Album ${store.photos.length}',
                  () => Navigator.of(context).push(MaterialPageRoute(builder: (_) => const AlbumScreen())),
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }

  Widget _typeButton(String type, IconData icon, String label, Color accent) {
    final sel = settings.photoType == type;
    return InkWell(
      borderRadius: BorderRadius.circular(20),
      onTap: () => settings.update(() => settings.photoType = type),
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
        decoration: BoxDecoration(color: sel ? accent : Colors.white10, borderRadius: BorderRadius.circular(20)),
        child: Row(mainAxisSize: MainAxisSize.min, children: [
          Icon(icon, size: 16, color: sel ? Colors.black : Colors.white70),
          const SizedBox(width: 6),
          Text(label, style: TextStyle(fontWeight: FontWeight.w800, fontSize: 12, color: sel ? Colors.black : Colors.white70)),
        ]),
      ),
    );
  }

  Widget _sideButton(IconData icon, String label, VoidCallback onTap) {
    return InkWell(
      borderRadius: BorderRadius.circular(16),
      onTap: onTap,
      child: SizedBox(
        width: 84,
        child: Padding(
          padding: const EdgeInsets.symmetric(vertical: 6),
          child: Column(mainAxisSize: MainAxisSize.min, children: [
            Icon(icon, color: Colors.white, size: 28),
            const SizedBox(height: 4),
            Text(label, style: const TextStyle(color: Colors.white70, fontSize: 11, fontWeight: FontWeight.w700)),
          ]),
        ),
      ),
    );
  }
}

class _GridPainter extends CustomPainter {
  @override
  void paint(Canvas canvas, Size size) {
    final p = Paint()
      ..color = Colors.white38
      ..strokeWidth = 1;
    for (var i = 1; i <= 2; i++) {
      canvas.drawLine(Offset(size.width * i / 3, 0), Offset(size.width * i / 3, size.height), p);
      canvas.drawLine(Offset(0, size.height * i / 3), Offset(size.width, size.height * i / 3), p);
    }
  }

  @override
  bool shouldRepaint(covariant CustomPainter oldDelegate) => false;
}
