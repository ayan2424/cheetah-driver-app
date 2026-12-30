import 'dart:io';

void main() {
  for (final channel in ['CodeGrape', 'Codester', 'SellAnyCode']) {
    final copy = File('${channel}_Listing_MobileApp.md').readAsStringSync();
    final claims = RegExp(
      r'standalone PHP|backend/|driver_app\.sql|Download Android Demo APK|'
      r'Downloadable Android Demo APK|demo APK is available|wake-on-lock',
      caseSensitive: false,
    );
    if (claims.hasMatch(copy) || !copy.contains('Enterprise')) {
      throw StateError('Check the bundle and device claims in $channel');
    }
  }
}
