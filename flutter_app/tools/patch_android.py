#!/usr/bin/env python3
"""Run by the GitHub workflow after `flutter create`:
   python3 patch_android.py <flutter project dir> <android_res dir>
   - adds the permissions the app needs to AndroidManifest.xml
   - sets the app name
   - copies the launcher icons
"""
import os, re, shutil, sys

proj, res = sys.argv[1], sys.argv[2]

KT = """package com.mbm.roadcam

import android.content.Intent
import android.net.Uri
import android.os.Build
import android.provider.Settings
import androidx.core.content.FileProvider
import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel
import java.io.File

class MainActivity : FlutterActivity() {
    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, "roadcam/installer").setMethodCallHandler { call, result ->
            if (call.method != "install") {
                result.notImplemented()
                return@setMethodCallHandler
            }
            try {
                if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O && !packageManager.canRequestPackageInstalls()) {
                    val s = Intent(Settings.ACTION_MANAGE_UNKNOWN_APP_SOURCES, Uri.parse("package:" + packageName))
                    s.addFlags(Intent.FLAG_ACTIVITY_NEW_TASK)
                    startActivity(s)
                    result.success("need_permission")
                    return@setMethodCallHandler
                }
                val path = call.argument<String>("path")!!
                val uri = FileProvider.getUriForFile(this, packageName + ".rcfileprovider", File(path))
                val i = Intent(Intent.ACTION_INSTALL_PACKAGE)
                i.data = uri
                i.putExtra(Intent.EXTRA_NOT_UNKNOWN_SOURCE, true)
                i.putExtra(Intent.EXTRA_RETURN_RESULT, false)
                i.addFlags(Intent.FLAG_GRANT_READ_URI_PERMISSION or Intent.FLAG_ACTIVITY_NEW_TASK)
                startActivity(i)
                result.success("ok")
            } catch (e: Exception) {
                result.error("install_failed", e.message, null)
            }
        }
    }
}
"""

manifest = os.path.join(proj, 'android', 'app', 'src', 'main', 'AndroidManifest.xml')
s = open(manifest, encoding='utf-8').read()

want = [
    '<uses-permission android:name="android.permission.INTERNET"/>',
    '<uses-permission android:name="android.permission.CAMERA"/>',
    '<uses-permission android:name="android.permission.ACCESS_FINE_LOCATION"/>',
    '<uses-permission android:name="android.permission.ACCESS_COARSE_LOCATION"/>',
    '<uses-permission android:name="android.permission.REQUEST_INSTALL_PACKAGES"/>',
    '<uses-permission android:name="android.permission.WRITE_EXTERNAL_STORAGE" android:maxSdkVersion="28"/>',
    '<uses-feature android:name="android.hardware.camera" android:required="false"/>',
    '<uses-feature android:name="android.hardware.location.gps" android:required="false"/>',
]
add = ''
for line in want:
    name = re.search(r'android:name="([^"]+)"', line).group(1)
    if name not in s:
        add += '    ' + line + '\n'

if '<application' not in s:
    sys.exit('AndroidManifest.xml has no <application> tag')
s = s.replace('<application', add + '    <application', 1)
s = re.sub(r'android:label="[^"]*"', 'android:label="Pro Road Cam"', s, count=1)
open(manifest, 'w', encoding='utf-8').write(s)
print('manifest patched')

# ---- direct installer (no "Open with" chooser): FileProvider + MainActivity channel ----
main_dir = os.path.join(proj, 'android', 'app', 'src', 'main')
xml_dir = os.path.join(main_dir, 'res', 'xml')
os.makedirs(xml_dir, exist_ok=True)
open(os.path.join(xml_dir, 'rc_paths.xml'), 'w').write(
    '<?xml version="1.0" encoding="utf-8"?>\n<paths>\n'
    '  <cache-path name="cache" path="."/>\n'
    '  <files-path name="files" path="."/>\n'
    '  <external-cache-path name="ext_cache" path="."/>\n</paths>\n')
s = open(manifest, encoding='utf-8').read()
if 'rcfileprovider' not in s:
    prov = ('        <provider android:name="androidx.core.content.FileProvider" '
            'android:authorities="${applicationId}.rcfileprovider" android:exported="false" '
            'android:grantUriPermissions="true">\n'
            '            <meta-data android:name="android.support.FILE_PROVIDER_PATHS" android:resource="@xml/rc_paths"/>\n'
            '        </provider>\n')
    s = s.replace('</application>', prov + '    </application>', 1)
    open(manifest, 'w', encoding='utf-8').write(s)

kt_dir = os.path.join(main_dir, 'kotlin', 'com', 'mbm', 'roadcam')
os.makedirs(kt_dir, exist_ok=True)
for old in ('MainActivity.java',):
    if os.path.exists(os.path.join(kt_dir, old)):
        os.remove(os.path.join(kt_dir, old))
open(os.path.join(kt_dir, 'MainActivity.kt'), 'w').write(KT)
print('installer channel written')

dst = os.path.join(proj, 'android', 'app', 'src', 'main', 'res')
PNG = b'\x89PNG\r\n\x1a\n'
if os.path.isdir(res):
    for d in sorted(os.listdir(res)):
        src_dir = os.path.join(res, d)
        if not (os.path.isdir(src_dir) and d.startswith('mipmap-')):
            continue
        out = os.path.join(dst, d)
        os.makedirs(out, exist_ok=True)
        for f in os.listdir(src_dir):
            fp = os.path.join(src_dir, f)
            # phone uploads can mangle file names: detect PNG by content, always save as ic_launcher.png
            if os.path.isfile(fp) and open(fp, 'rb').read(8) == PNG:
                shutil.copy(fp, os.path.join(out, 'ic_launcher.png'))
                break
    print('icons copied')

# safety: Android resource merger only accepts .xml/.png - remove anything else
for root, _, files in os.walk(dst):
    for f in files:
        if not f.lower().endswith(('.xml', '.png', '.webp', '.jpg')):
            os.remove(os.path.join(root, f))
            print('removed stray resource', os.path.join(root, f))
