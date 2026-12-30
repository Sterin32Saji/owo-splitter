// A door with the real models for a check with a real phone, beside an app that may be open: flutter test test/real_door.dart with
// OWO_SPLIT, OWO_STEMS, MODEL=<Mel-Band RoFormer file>, SAY=<file that gets "code port">. Open until SAY is deleted, 20 minutes at most.
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:owo_splitter/core/models.dart';
import 'package:owo_splitter/core/splitter.dart';
import 'package:owo_splitter/link/door.dart';
import 'package:owo_splitter/link/wire.dart';

class _One extends ModelStore {
  _One(super.dir);
  @override
  File fileOf(VoiceModel m) => File(Platform.environment['MODEL']!);
  @override
  bool has(VoiceModel m) => m == melBand;
}

void main() => test('open', () async {
      final e = Platform.environment, dir = Directory.systemTemp.createTempSync('real_door'), say = File(e['SAY']!);
      final sp = Splitter(Engine(e['OWO_SPLIT']!, e['OWO_STEMS']!), _One(dir)), door = Door(sp, dir, keep: (_) async {});
      await door.open(port: usualPort + 1);
      say.writeAsStringSync('${door.code} ${door.port}\n');
      for (var i = 0; i < 1200 && say.existsSync(); i++) {
        await Future<void>.delayed(const Duration(seconds: 1));
      }
      sp.stopAll();
      await door.shut();
      dir.deleteSync(recursive: true);
    }, timeout: const Timeout(Duration(minutes: 25)));
