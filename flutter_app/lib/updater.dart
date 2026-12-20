import 'dart:convert';
import 'dart:io';

import 'package:flutter/services.dart';
import 'package:http/http.dart' as http;
import 'package:open_filex/open_filex.dart';
import 'package:package_info_plus/package_info_plus.dart';
import 'package:path_provider/path_provider.dart';

class UpdateInfo {
  final String tag;
  final int code;
  final String url;
  final int size;
  final bool newer;
  final int currentCode;
  final String currentName;
  UpdateInfo({
    required this.tag,
    required this.code,
    required this.url,
    required this.size,
    required this.newer,
    required this.currentCode,
    required this.currentName,
  });
}

/// In-app update / re-install through the GitHub Releases of this repo.
/// The workflow signs every build with the same key, so the new APK installs OVER the old app.
class Updater {
  /// Set by the workflow:  --dart-define=GITHUB_REPO=owner/repo
  static const repo = String.fromEnvironment('GITHUB_REPO', defaultValue: 'Tharusha69/ROADCAM');

  static const _channel = MethodChannel('roadcam/installer');

  static Future<PackageInfo> info() => PackageInfo.fromPlatform();

  static Future<UpdateInfo> check() async {
    final pi = await PackageInfo.fromPlatform();
    final cur = int.tryParse(pi.buildNumber) ?? 0;
    final r = await http.get(
      Uri.parse('https://api.github.com/repos/$repo/releases/latest'),
      headers: {'Accept': 'application/vnd.github+json', 'User-Agent': 'RoadCam-App'},
    ).timeout(const Duration(seconds: 20));
    if (r.statusCode == 404) throw Exception('No release published yet (run the GitHub workflow first)');
    if (r.statusCode != 200) throw Exception('GitHub answered HTTP ${r.statusCode}');
    final j = jsonDecode(r.body) as Map<String, dynamic>;
    final tag = (j['tag_name'] ?? '') as String;
    final body = (j['body'] ?? '') as String;

    String? url;
    var size = 0;
    for (final a in (j['assets'] ?? []) as List) {
      final m = a as Map<String, dynamic>;
      if (((m['name'] ?? '') as String).toLowerCase().endsWith('.apk')) {
        url = m['browser_download_url'] as String?;
        size = ((m['size'] ?? 0) as num).toInt();
        break;
      }
    }
    if (url == null) throw Exception('Latest release has no APK file');

    var code = 0;
    final m1 = RegExp(r'versionCode\s*=\s*(\d+)').firstMatch(body);
    if (m1 != null) {
      code = int.parse(m1.group(1)!);
    } else {
      final m2 = RegExp(r'(\d+)$').firstMatch(tag);
      if (m2 != null) code = int.parse(m2.group(1)!);
    }
    return UpdateInfo(
      tag: tag,
      code: code,
      url: url,
      size: size,
      newer: code > cur,
      currentCode: cur,
      currentName: pi.version,
    );
  }

  static Future<UpdateInfo?> checkQuiet() async {
    try {
      return await check();
    } catch (_) {
      return null;
    }
  }

  /// Downloads the APK (progress 0..1) and opens the Android installer.
  static Future<void> install(UpdateInfo u, void Function(double) onProgress) async {
    final tmp = await getTemporaryDirectory();
    final dir = Directory('${tmp.path}/apk');
    if (dir.existsSync()) dir.deleteSync(recursive: true);
    dir.createSync(recursive: true);
    final file = File('${dir.path}/RoadCam.apk');

    final client = http.Client();
    try {
      final req = http.Request('GET', Uri.parse(u.url))..headers['User-Agent'] = 'RoadCam-App';
      final resp = await client.send(req).timeout(const Duration(seconds: 30));
      if (resp.statusCode != 200) throw Exception('Download failed (HTTP ${resp.statusCode})');
      final total = resp.contentLength ?? u.size;
      final sink = file.openWrite();
      var got = 0;
      await for (final chunk in resp.stream) {
        sink.add(chunk);
        got += chunk.length;
        if (total > 0) onProgress(got / total);
      }
      await sink.flush();
      await sink.close();
      if (total > 0 && file.lengthSync() != total) throw Exception('Download incomplete, try again');
    } finally {
      client.close();
    }

    // Direct call to the system package installer (no "Open with" chooser).
    try {
      final r = await _channel.invokeMethod<String>('install', {'path': file.path});
      if (r == 'ok') return;
      if (r == 'need_permission') {
        throw Exception('Allow "Install unknown apps" for Pro Road Cam in the screen that just opened, then press Update again.');
      }
    } on MissingPluginException {
      // fall through to the generic opener
    } on PlatformException {
      // fall through to the generic opener
    }

    final res = await OpenFilex.open(file.path, type: 'application/vnd.android.package-archive');
    if (res.type != ResultType.done) {
      throw Exception(res.message.isEmpty
          ? 'Could not open the installer. Allow "Install unknown apps" for Pro Road Cam and try again.'
          : res.message);
    }
  }
}
