// Phone and computer over real sockets, with the real separation program and a stand-in for the trained models:
// OWO_SPLIT=<program> OWO_STEMS=<stand-in library> flutter test
import 'dart:io';
import 'dart:math' as math;
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:owo_splitter/core/models.dart';
import 'package:owo_splitter/core/splitter.dart';
import 'package:owo_splitter/link/door.dart';
import 'package:owo_splitter/link/wire.dart';

import 'phone.dart';

class PretendModels extends ModelStore {
  PretendModels(super.dir, this.have);
  final Set<VoiceModel> have;
  @override
  File fileOf(VoiceModel m) => File('${dir.path}/${m.id}');
  @override
  bool has(VoiceModel m) => have.contains(m);
}

File wav(String path, double seconds) {
  final n = (44100 * seconds).round(), d = ByteData(44 + n * 4);
  void s(int at, String t) => [for (var i = 0; i < t.length; i++) d.setUint8(at + i, t.codeUnitAt(i))];
  s(0, 'RIFF');
  d.setUint32(4, 36 + n * 4, Endian.little);
  s(8, 'WAVEfmt ');
  d
    ..setUint32(16, 16, Endian.little)
    ..setUint16(20, 1, Endian.little)
    ..setUint16(22, 2, Endian.little)
    ..setUint32(24, 44100, Endian.little)
    ..setUint32(28, 176400, Endian.little)
    ..setUint16(32, 4, Endian.little)
    ..setUint16(34, 16, Endian.little);
  s(36, 'data');
  d.setUint32(40, n * 4, Endian.little);
  for (var i = 0; i < n; i++) {
    d
      ..setInt16(44 + i * 4, (9000 * math.sin(i * 0.05)).round(), Endian.little)
      ..setInt16(46 + i * 4, (6000 * math.sin(i * 0.031)).round(), Endian.little);
  }
  return File(path)..writeAsBytesSync(d.buffer.asUint8List());
}

void main() {
  final prog = Platform.environment['OWO_SPLIT'], lib = Platform.environment['OWO_STEMS'];
  final skip = prog == null || lib == null ? 'needs OWO_SPLIT and OWO_STEMS' : null;
  late Directory dir;
  late Splitter sp;
  late Door door;
  late TestPhone phone;
  late File song;
  var kept = '';
  setUp(() async {
    dir = Directory.systemTemp.createTempSync('door');
    File('${dir.path}/melband').writeAsStringSync('0.5');
    song = wav('${dir.path}/in.wav', 3);
    sp = Splitter(Engine(prog ?? '', lib ?? ''), PretendModels(dir, {melBand}));
    door = Door(sp, Directory('${dir.path}/phones'), keep: (l) async => kept = phonesToText(l));
    await door.open(port: 0, on: InternetAddress.loopbackIPv4);
    phone = TestPhone();
  });
  tearDown(() async {
    sp.stopAll();
    await door.shut();
    dir.deleteSync(recursive: true);
  });
  List<FileSystemEntity> left() => Directory('${dir.path}/phones').existsSync() ? Directory('${dir.path}/phones').listSync() : [];
  // Windows needs a moment more than the others until a file is free.
  Future<void> cleared() async {
    for (var i = 0; i < 40 && (i < 2 || left().isNotEmpty || sp.jobs.isNotEmpty); i++) {
      await Future<void>.delayed(const Duration(milliseconds: 100));
    }
  }


  test('a phone pairs, hands over a song and gets both halves; nothing of it stays', () async {
    final code = door.code;
    final (w, modes) = await phone.pair(door.port!, code);
    expect(modes, ['high'], reason: 'only what this computer has the models for');
    expect(door.code, isNot(code), reason: 'a code opens once');
    final (all, at, verdict) = await phone.split(w, song, 'high');
    expect(String.fromCharCodes(all.take(8)), 'OWOVOC1\n');
    final frames = ByteData.sublistView(all).getInt64(8, Endian.little);
    expect(frames, closeTo(3 * 48000, 64));
    expect(all.length, 16 + (frames / 1024).ceil() * 2064);
    expect(at.length, greaterThan(4));
    expect([...at]..sort(), at);
    expect(verdict, isEmpty);
    await cleared();
    expect(left(), isEmpty);
    expect(sp.jobs, isEmpty);
    // Later, and after a restart: no code.
    final again = phonesFromText(kept);
    expect(again.single.name, 'Test phone');
    final (w2, m2) = await phone.back(door.port!);
    expect(m2, ['high']);
    w2.close();
  }, skip: skip);

  test('strangers stay outside', () async {
    await expectLater(phone.pair(door.port!, door.code == '000000' ? '000001' : '000000'), throwsA(isA<Refused>().having((e) => e.what, 'what', 'code')));
    final (w, _) = await phone.pair(door.port!, door.code);
    w.close();
    phone.key![0] ^= 1;
    await expectLater(phone.back(door.port!), throwsA(isA<Refused>()));
    phone.key![0] ^= 1;
    await door.forget(door.phones.single);
    await expectLater(phone.back(door.port!), throwsA(isA<Refused>().having((e) => e.what, 'what', 'gone')));
    final first = door.code;
    for (var i = 0; i < 8; i++) {
      await expectLater(phone.pair(door.port!, first == '000000' ? '000001' : '000000'), throwsA(isA<Refused>()));
    }
    expect(door.code, isNot(first), reason: 'eight wrong guesses use a code up');
    // Whoever goes on guessing is slowed down; the right code still opens, and then all is quick again.
    Door.slow = const Duration(milliseconds: 400);
    final clock = Stopwatch()..start();
    (await phone.pair(door.port!, door.code)).$1.close();
    expect(clock.elapsedMilliseconds, greaterThanOrEqualTo(400));
    clock.reset();
    (await phone.pair(door.port!, door.code)).$1.close();
    expect(clock.elapsedMilliseconds, lessThan(400));
    Door.slow = const Duration(seconds: 5);
  }, skip: skip);

  test('a phone that goes away finds its song done when it comes back; one that says stop, stops', () async {
    final (w, _) = await phone.pair(door.port!, door.code);
    await expectLater(phone.split(w, song, 'high', told: (v) {
      if (v > 0.1) w.close();
    }), throwsA(isA<WireError>()));
    expect(sp.jobs.single.over, isFalse);
    await sp.jobs.single.ended;
    // Another phone cannot take it, even when it knows the ticket.
    final (wo, _) = await TestPhone().pair(door.port!, door.code);
    wo.send({'do': 'again', 'ticket': phone.ticket});
    expect((await wo.nextWords())['no'], 'ticket');
    final (w2, _) = await phone.back(door.port!);
    final (all, _, _) = await phone.again(w2);
    expect(String.fromCharCodes(all.take(8)), 'OWOVOC1\n');
    await cleared();
    expect(sp.jobs, isEmpty);
    expect(left(), isEmpty);

    final (w3, _) = await phone.back(door.port!);
    await expectLater(phone.split(w3, song, 'high', told: (v) {
      if (v > 0.1 && !w3.closed) {
        w3.send({'do': 'stop'});
        w3.finish();
      }
    }), throwsA(isA<WireError>()));
    await cleared();
    expect(sp.jobs, isEmpty);
    expect(left(), isEmpty);
  }, skip: skip);

  test('what cannot be done is said', () async {
    final (w, _) = await phone.pair(door.port!, door.code);
    await expectLater(phone.split(w, song, 'studio'), throwsA(isA<Refused>().having((e) => e.what, 'what', 'models')));
    final bad = File('${dir.path}/bad.wav')..writeAsBytesSync(List.filled(5000, 7));
    final (w2, _) = await phone.back(door.port!);
    await expectLater(phone.split(w2, bad, 'high'), throwsA(isA<Refused>().having((e) => '${e.why}', 'why', contains('cannot be read'))));
    await cleared();
    expect(left(), isEmpty);
  }, skip: skip);

  test('studio compares the models and says how sure they are', () async {
    for (final (m, v) in [(melBand, '0.5'), (bsRoformer, '0.5'), (demucs, '0.2')]) {
      File('${dir.path}/${m.id}').writeAsStringSync(v);
      (sp.models as PretendModels).have.add(m);
    }
    final j = sp.add(SplitJob(title: 'Song', song: song.path, mode: Mode.studio, dir: Directory('${dir.path}/out')));
    await j.ended;
    expect(j.state, JobState.done, reason: '${j.error}');
    expect(j.quality!.agree.keys, [melBand.name, bsRoformer.name, demucs.name]);
    expect(j.quality!.agree[melBand.name]!, greaterThan(j.quality!.agree[demucs.name]!));
    expect(File(j.voice).lengthSync(), 44 + 44100 * 3 * 8);
    expect(File(j.music).lengthSync(), File(j.voice).lengthSync());
  }, skip: skip);
}
