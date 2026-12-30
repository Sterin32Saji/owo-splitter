import 'dart:io';
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:flutter_test/flutter_test.dart';

/// The apps wear our logo, not the one of the Flutter template (made by tool/icons.py).
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  Future<(int, int, int)> colour(List<int> png) async {
    final i = (await (await ui.instantiateImageCodec(Uint8List.fromList(png))).getNextFrame()).image;
    final b = (await i.toByteData())!, at = (i.height ~/ 4 * i.width + i.width ~/ 2) * 4;
    return (b.getUint8(at), b.getUint8(at + 1), b.getUint8(at + 2));
  }

  for (final s in [16, 32, 64, 128, 256, 512, 1024]) {
    test('Mac, $s points', () async {
      final (r, g, b) = await colour(File('macos/Runner/Assets.xcassets/AppIcon.appiconset/app_icon_$s.png').readAsBytesSync());
      expect(g > 200 && r > 170 && b < 120, isTrue, reason: 'above the letters it is lime, here $r $g $b');
    });
  }

  test('Windows', () {
    final d = File('windows/runner/resources/app_icon.ico').readAsBytesSync(), h = d.buffer.asByteData();
    expect(h.getUint16(4, Endian.little), 7);
    // The first picture is 256 wide, 32 bits, rows from below: blue, green, red.
    final at = h.getUint32(6 + 12, Endian.little) + 40 + (192 * 256 + 128) * 4;
    expect(d[at + 1] > 200 && d[at + 2] > 170 && d[at] < 120, isTrue, reason: '${d.sublist(at, at + 4)}');
  });
}
