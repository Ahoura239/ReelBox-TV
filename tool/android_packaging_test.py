#!/usr/bin/env python3
"""Exercise phone and TV manifest/resource packaging without building APKs."""

import argparse
import base64
import fcntl
from pathlib import Path
import struct
import subprocess
import xml.etree.ElementTree as ET

ROOT = Path(__file__).resolve().parents[1]
INTERMEDIATES = ROOT / 'build/app/intermediates'
MANIFEST = INTERMEDIATES / 'merged_manifest/release/processReleaseMainManifest/AndroidManifest.xml'
RESOURCES = INTERMEDIATES / 'packaged_res/release/packageReleaseResources'
NS = {'android': 'http://schemas.android.com/apk/res/android'}
ANDROID = '{' + NS['android'] + '}'
BANNER = 'reelbox_tv_banner'


def verify_packaging(manifest_path, resources, tv):
    manifest = ET.parse(manifest_path).getroot()
    package = 'org.reelbox.tv' if tv else 'org.reelbox.app'
    label = 'Reelbox TV' if tv else 'Reelbox'
    assert manifest.get('package') == package, f'Expected {package}, got {manifest.get("package")}'
    assert manifest.find('uses-sdk').get(ANDROID + 'minSdkVersion') == '24'
    assert (manifest.find("uses-permission[@android:name='android.permission.REQUEST_INSTALL_PACKAGES']", NS) is not None) != tv
    app = manifest.find('application')
    assert app.get(ANDROID + 'label') == label, f'Expected app label {label}'

    activity = app.find("activity[@android:name='org.reelbox.reelbox.MainActivity']", NS)
    assert activity is not None and activity.get(ANDROID + 'exported') == 'true'

    def main_intents(component, category):
        return [intent for intent in component.findall('intent-filter')
                if intent.find("action[@android:name='android.intent.action.MAIN']", NS) is not None
                and intent.find(f"category[@android:name='android.intent.category.{category}']", NS) is not None]

    assert len(main_intents(activity, 'LAUNCHER')) == 1, 'Normal MAIN/LAUNCHER changed'
    leanback = main_intents(activity, 'LEANBACK_LAUNCHER')
    all_leanback = app.findall("*/intent-filter/category[@android:name='android.intent.category.LEANBACK_LAUNCHER']", NS)
    assert len(leanback) == len(all_leanback) == int(tv), 'Wrong Leanback launcher routing'
    if tv:
        assert leanback != main_intents(activity, 'LAUNCHER'), 'TV needs its own MAIN intent filter'

    for feature, required in [('android.software.leanback', 'true'),
                              ('android.hardware.touchscreen', 'false')]:
        features = manifest.findall(f"uses-feature[@android:name='{feature}']", NS)
        assert len(features) == int(tv), f'{feature}: wrong declaration count'
        if tv:
            assert features[0].get(ANDROID + 'required') == required, f'{feature}: expected required={required}'

    assert app.get(ANDROID + 'banner') == (f'@drawable/{BANNER}' if tv else None)
    assert activity.get(ANDROID + 'banner') is None, 'Unexpected activity banner override'
    banners = sorted(resources.glob(f'drawable*/{BANNER}.png'))
    if tv:
        qualifiers = [path.parent.name.removesuffix('-v4') for path in banners]
        assert qualifiers == ['drawable-fa-xhdpi', 'drawable-xhdpi'], f'Wrong TV banner qualifiers: {qualifiers}'
        for banner in banners:
            with banner.open('rb') as stream:
                header = stream.read(24)
            assert header[:16] == b'\x89PNG\r\n\x1a\n\x00\x00\x00\rIHDR', f'{banner}: not PNG'
            assert struct.unpack('>II', header[16:24]) == (320, 180), f'{banner}: wrong size'
    else:
        assert not banners, 'TV banner leaked into phone resources'

    provider = app.find("provider[@android:name='androidx.core.content.FileProvider']", NS)
    assert provider is not None and provider.get(ANDROID + 'authorities') == f'{package}.files'
    for provider in app.findall('provider'):
        for authority in provider.get(ANDROID + 'authorities', '').split(';'):
            assert authority.startswith(package + '.'), f'Provider authority not isolated: {authority}'


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument('--offline', action='store_true', help='Use cached Gradle dependencies only')
    args = parser.parse_args()
    gradle = ['./gradlew', '--console=plain', '-Ptarget-platform=android-arm64',
              ':app:processReleaseMainManifest', ':app:packageReleaseResources']
    if args.offline:
        gradle.append('--offline')

    cases = [
        ('default phone', False, ()),
        ('TV with other Dart defines', True, ('EXAMPLE=REELBOX_TV=false', 'REELBOX_TV=true', 'OTHER=x=y')),
        ('explicit phone after TV', False, ('EXAMPLE=REELBOX_TV=true', 'REELBOX_TV=false', 'OTHER=x=y')),
    ]
    with (ROOT / '.tooling.lock').open('a') as lock:
        fcntl.flock(lock, fcntl.LOCK_EX)
        for description, tv, defines in cases:
            print(f'Checking {description}', flush=True)
            encoded = ','.join(base64.b64encode(value.encode()).decode() for value in defines)
            subprocess.run(gradle + ([f'-Pdart-defines={encoded}'] if defines else []),
                           cwd=ROOT / 'android', check=True)
            verify_packaging(MANIFEST, RESOURCES, tv)
            print(f'PASS: {description}', flush=True)


if __name__ == '__main__':
    main()
