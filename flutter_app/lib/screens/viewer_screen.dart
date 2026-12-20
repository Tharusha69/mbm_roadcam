import 'dart:io';

import 'package:flutter/material.dart';

import '../models.dart';
import '../services.dart';
import '../store.dart';
import '../util.dart';
import 'restamp_sheet.dart';

class ViewerScreen extends StatefulWidget {
  final List<int> ids;
  final int index;
  const ViewerScreen({super.key, required this.ids, required this.index});

  @override
  State<ViewerScreen> createState() => _ViewerScreenState();
}

class _ViewerScreenState extends State<ViewerScreen> {
  late final PageController _pc = PageController(initialPage: widget.index);
  late int _i = widget.index;
  late final List<int> _ids = List<int>.from(widget.ids);
  bool _busy = false;
  bool _showOriginal = false;

  @override
  void dispose() {
    _pc.dispose();
    super.dispose();
  }

  Photo? get _cur => (_i >= 0 && _i < _ids.length) ? store.byId(_ids[_i]) : null;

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

  Future<void> _delete(Photo p) async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (c) => AlertDialog(
        title: const Text('Delete this photo?'),
        actions: [
          TextButton(onPressed: () => Navigator.pop(c, false), child: const Text('Cancel')),
          FilledButton(onPressed: () => Navigator.pop(c, true), child: const Text('Delete')),
        ],
      ),
    );
    if (ok != true) return;
    await store.deletePhotos([p.id]);
    if (!mounted) return;
    _ids.remove(p.id);
    if (_ids.isEmpty) {
      Navigator.of(context).pop();
    } else {
      setState(() {
        if (_i >= _ids.length) _i = _ids.length - 1;
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    return AnimatedBuilder(
      animation: store,
      builder: (context, _) {
        final p = _cur;
        return Scaffold(
          backgroundColor: Colors.black,
          appBar: AppBar(
            backgroundColor: Colors.black,
            foregroundColor: Colors.white,
            title: Text(p == null ? '' : '${p.time} • ${p.date}', style: const TextStyle(fontSize: 14)),
            actions: [
              IconButton(
                tooltip: _showOriginal ? 'Show stamped' : 'Show original',
                icon: Icon(_showOriginal ? Icons.layers : Icons.layers_clear_outlined),
                onPressed: () => setState(() => _showOriginal = !_showOriginal),
              ),
            ],
          ),
          body: Column(
            children: [
              Expanded(
                child: PageView.builder(
                  controller: _pc,
                  itemCount: _ids.length,
                  onPageChanged: (v) => setState(() => _i = v),
                  itemBuilder: (_, i) {
                    final ph = store.byId(_ids[i]);
                    if (ph == null) return const SizedBox();
                    return InteractiveViewer(
                      child: Center(
                        child: Image.file(File(store.path(_showOriginal ? ph.original : ph.stamped)), fit: BoxFit.contain, gaplessPlayback: true),
                      ),
                    );
                  },
                ),
              ),
              if (_busy) const LinearProgressIndicator(),
              if (p != null) _info(p),
              if (p != null)
                SafeArea(
                  top: false,
                  child: Padding(
                    padding: const EdgeInsets.fromLTRB(10, 2, 10, 10),
                    child: Row(
                      children: [
                        _act(Icons.download, 'Save', () => _guard(() => savePhotosToGallery([p]).then((_) {}), ok: '⬇️ Saved to gallery (Pictures/RoadCam)')),
                        _act(Icons.share, 'Share', () => _guard(() => sharePhotos([p]))),
                        _act(Icons.edit_calendar_outlined, 'Re-stamp', () async {
                          await showRestampSheet(context, [p]);
                        }),
                        _act(Icons.delete_outline, 'Delete', () => _delete(p)),
                      ],
                    ),
                  ),
                ),
            ],
          ),
        );
      },
    );
  }

  Widget _info(Photo p) {
    const s = TextStyle(color: Colors.white70, fontSize: 12);
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 8, 16, 6),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text('${p.type == 'self' ? '🤳 Self' : '📷 Poster'}${p.route.isEmpty ? '' : '  •  ${p.route}'}', style: s.copyWith(fontWeight: FontWeight.w800)),
          Text('📍 ${p.location.isEmpty ? 'Unknown' : p.location}', style: s),
          Text('📱 ${p.device}   ${p.coords}', style: s.copyWith(fontSize: 11, color: Colors.white38)),
        ],
      ),
    );
  }

  Widget _act(IconData icon, String label, VoidCallback onTap) => Expanded(
        child: InkWell(
          onTap: _busy ? null : onTap,
          borderRadius: BorderRadius.circular(12),
          child: Padding(
            padding: const EdgeInsets.symmetric(vertical: 8),
            child: Column(mainAxisSize: MainAxisSize.min, children: [
              Icon(icon, color: Colors.white),
              const SizedBox(height: 3),
              Text(label, style: const TextStyle(color: Colors.white70, fontSize: 11, fontWeight: FontWeight.w700)),
            ]),
          ),
        ),
      );
}
