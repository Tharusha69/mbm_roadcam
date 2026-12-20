#!/usr/bin/env python3
"""Run by the GitHub workflow after `flutter create`:
   python3 patch_android.py <flutter project dir> <android_res dir>
   - adds the permissions the app needs to AndroidManifest.xml
   - sets the app name
   - copies the launcher icons
"""
import os, re, shutil, sys

proj, res = sys.argv[1], sys.argv[2]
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

dst = os.path.join(proj, 'android', 'app', 'src', 'main', 'res')
if os.path.isdir(res):
    for d in os.listdir(res):
        src_dir = os.path.join(res, d)
        if not os.path.isdir(src_dir):
            continue
        os.makedirs(os.path.join(dst, d), exist_ok=True)
        for f in os.listdir(src_dir):
            shutil.copy(os.path.join(src_dir, f), os.path.join(dst, d, f))
    print('icons copied')
