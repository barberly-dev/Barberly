import 'package:barberly_core/remote_content.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  group('BarberlyRemoteContent.fromMap', () {
    test('parses supported text, colors and HTTPS image URLs', () {
      final content = BarberlyRemoteContent.fromMap({
        'enabled': true,
        'title': 'عنوان الإعلان',
        'body': 'نص مختصر',
        'backgroundColor': '#102030',
        'accentColor': '#AABBCC',
        'imageUrl': 'https://example.com/banner.png',
      });

      expect(content.enabled, isTrue);
      expect(content.title, 'عنوان الإعلان');
      expect(content.body, 'نص مختصر');
      expect(content.backgroundColor.toARGB32(), 0xFF102030);
      expect(content.accentColor.toARGB32(), 0xFFAABBCC);
      expect(content.imageUrl?.scheme, 'https');
    });

    test('rejects non-HTTPS images and falls back from invalid colors', () {
      final content = BarberlyRemoteContent.fromMap({
        'enabled': true,
        'title': 'عنوان',
        'body': 'نص',
        'backgroundColor': 'red',
        'accentColor': '#12',
        'imageUrl': 'http://example.com/banner.png',
      });

      expect(content.imageUrl, isNull);
      expect(content.backgroundColor.toARGB32(), 0xFF171719);
      expect(content.accentColor.toARGB32(), 0xFFFFB547);
    });

    test('bounds remote text lengths', () {
      final content = BarberlyRemoteContent.fromMap({
        'title': List.filled(120, 'x').join(),
        'body': List.filled(400, 'y').join(),
      });

      expect(content.title.length, 90);
      expect(content.body.length, 280);
    });
  });
}
