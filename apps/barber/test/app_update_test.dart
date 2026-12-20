import 'package:barberly_core/app_update.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('compares semantic versions numerically', () {
    expect(compareBarberlyVersions('1.10.0', '1.9.9'), greaterThan(0));
    expect(compareBarberlyVersions('v1.2.3', '1.2.3'), 0);
    expect(compareBarberlyVersions('2.0.0', '1.99.99'), greaterThan(0));
  });

  test('rejects malformed semantic versions', () {
    expect(
      () => compareBarberlyVersions('1.2', '1.2.0'),
      throwsFormatException,
    );
  });

  test('accepts complete HTTPS update metadata for the barber app', () {
    final manifest = BarberlyUpdateManifest.fromMap('barber', {
      'applicationId': 'com.barberly.barberly_barber',
      'version': '1.1.0',
      'buildNumber': 3,
      'minimumSupportedBuildNumber': 2,
      'downloadUrl': 'https://downloads.example.com/barberly-barber.apk',
      'sha256': List.filled(64, 'a').join(),
      'releaseNotes': 'تحسينات وإصلاحات.',
    });

    expect(manifest.appId, 'barber');
    expect(manifest.version, '1.1.0');
    expect(manifest.buildNumber, 3);
    expect(manifest.isMandatoryFor(1), isTrue);
    expect(manifest.isMandatoryFor(2), isFalse);
  });

  test('accepts owner update metadata with the native owner package ID', () {
    final manifest = BarberlyUpdateManifest.fromMap('owner', {
      'applicationId': 'com.barberly.barberly_owner',
      'version': '2.5.0',
      'buildNumber': 16,
      'minimumSupportedBuildNumber': 0,
      'downloadUrl': 'https://downloads.example.com/barberly-owner.apk',
      'sha256': List.filled(64, 'b').join(),
      'releaseNotes': 'تحسينات تطبيق المالك.',
    });
    expect(manifest.appId, 'owner');
    expect(manifest.applicationId, 'com.barberly.barberly_owner');
    expect(manifest.version, '2.5.0');
    expect(manifest.buildNumber, 16);
  });

  test('rejects non-HTTPS update URLs', () {
    expect(
      () => BarberlyUpdateManifest.fromMap('barber', {
        'applicationId': 'com.barberly.barberly_barber',
        'version': '1.1.0',
        'buildNumber': 3,
        'downloadUrl': 'http://downloads.example.com/barber.apk',
        'sha256': List.filled(64, 'a').join(),
      }),
      throwsFormatException,
    );
  });

  test('rejects invalid checksums and unknown app targets', () {
    final common = {
      'applicationId': 'com.barberly.barberly_barber',
      'version': '1.1.0',
      'buildNumber': 3,
      'downloadUrl': 'https://downloads.example.com/barber.apk',
      'sha256': 'not-a-sha256',
    };

    expect(
      () => BarberlyUpdateManifest.fromMap('barber', common),
      throwsFormatException,
    );
    expect(
      () => BarberlyUpdateManifest.fromMap('admin', {
        ...common,
        'sha256': List.filled(64, 'a').join(),
      }),
      throwsFormatException,
    );
  });
}
