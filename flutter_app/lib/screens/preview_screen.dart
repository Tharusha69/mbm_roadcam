import 'dart:io';

import 'package:flutter/material.dart';

import '../services.dart';
import '../store.dart';
import '../util.dart';

/// Shown right after a photo is taken. The photo is already in the album.
class PreviewScreen extends StatefulWidget {
  final int photoId;
  const PreviewScreen({super.key, required this.photoId});

  @override
  State<PreviewScreen> createState() => _PreviewScreenState();
}

class _PreviewScreenState extends State<PreviewScreen> {
  bool _busy = false;

  Future<void> _run(Future<void> Function() job, String okMsg) async {
    setState(() => _busy = true);
    try {
      await job();
      if (mounted && okMsg.isNotEmpty) toast(context, okMsg);
    } catch (e) {
      if (mounted) toast(context, '$e', error: true);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final p = store.byId(widget.photoId);
    if (p == null) {
      return const Scaffold(body: Center(child: Text('Photo not found')));
    }
    return Scaffold(
      backgroundColor: Colors.black,
      appBar: AppBar(
        backgroundColor: Colors.black,
        foregroundColor: Colors.white,
        title: Text('${p.time} • ${p.date}', style: const TextStyle(fontSize: 14)),
      ),
      body: Column(
        children: [
          Expanded(
            child: InteractiveViewer(
              child: Center(child: Image.file(File(store.path(p.stamped)), fit: BoxFit.contain)),
            ),
          ),
          if (_busy) const LinearProgressIndicator(),
          Padding(
            padding: const EdgeInsets.fromLTRB(12, 10, 12, 6),
            child: Text(
              'Saved in the album ✓   •   ${p.type == 'self' ? 'Self photo' : 'Poster photo'}${p.route.isEmpty ? '' : '   •   ${p.route}'}',
              style: const TextStyle(color: Colors.white60, fontSize: 12),
              textAlign: TextAlign.center,
            ),
          ),
          SafeArea(
            top: false,
            child: Padding(
              padding: const EdgeInsets.fromLTRB(12, 4, 12, 12),
              child: Row(
                children: [
                  Expanded(
                    child: FilledButton.icon(
                      onPressed: _busy ? null : () => _run(() => savePhotosToGallery([p]), 'Saved to gallery (Pictures/RoadCam)'),
                      icon: const Icon(Icons.download),
                      label: const Text('Save'),
                    ),
                  ),
                  const SizedBox(width: 8),
                  Expanded(
                    child: FilledButton.tonalIcon(
                      onPressed: _busy ? null : () => _run(() => sharePhotos([p]), ''),
                      icon: const Icon(Icons.share),
                      label: const Text('Share'),
                    ),
                  ),
                  const SizedBox(width: 8),
                  IconButton.filledTonal(
                    tooltip: 'Delete',
                    onPressed: _busy
                        ? null
                        : () async {
                            await store.deletePhotos([p.id]);
                            if (mounted) Navigator.of(context).pop();
                          },
                    icon: const Icon(Icons.delete_outline),
                  ),
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }
}
