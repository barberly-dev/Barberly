import 'package:flutter_test/flutter_test.dart';
import 'package:barberly_owner/main.dart';

void main() {
  test('owner dashboard uses the live BARBERLY HTTPS host', () {
    final uri = Uri.parse(ownerDashboardUri);
    expect(uri.scheme, 'https');
    expect(uri.host, 'barberly-1f089.web.app');
  });
}
