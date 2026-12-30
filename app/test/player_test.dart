// The sound engine through its door, and the songs that come back after a restart: OWO_PLAY=<owo-play library> flutter test
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:owo_splitter/core/models.dart';
import 'package:owo_splitter/core/player.dart';
import 'package:owo_splitter/core/splitter.dart';

import 'door_test.dart' show PretendModels, wav;

void main() {
  final lib = Platform.environment['OWO_PLAY'];
  late Directory dir;
  setUp(() => dir = Directory.systemTemp.createTempSync('player'));
  tearDown(() => dir.deleteSync(recursive: true));

  test('pictures and mixes of real files, with any name', skip: lib == null ? 'needs OWO_PLAY' : null, () async {
    final f = wav('${dir.path}/ദോശ é.wav', 2).path, p = Player(lib!), to = '${dir.path}/out.wav';
    final a = (await p.peaks(f, n: 50))!;
    expect(a.seconds, closeTo(2, 0.001));
    expect(a.all[20], closeTo(9000 / 32768, 0.01));
    expect(await p.peaks('${dir.path}/none.wav'), isNull);
    expect(await p.save(f, 0.5, f, 0, to), isNull);
    expect((await p.peaks(to, n: 10))!.all[4], closeTo(4500 / 32768, 0.01));
    expect(await p.save('${dir.path}/none.wav', 1, f, 1, to), contains('cannot be read'));
    expect(await p.save(f, 1, f, 1, '${dir.path}/no/such/place.wav'), contains('could not be saved'));
  });

  test('songs come back, half made ones do not', () async {
    final songs = Directory('${dir.path}/songs');
    Directory make(String n, {bool whole = true, String? job}) {
      final d = Directory('${songs.path}/$n')..createSync(recursive: true);
      if (whole) wav('${d.path}/music.wav', 1);
      wav('${d.path}/voice.wav', 1);
      if (job != null) File('${d.path}/job.json').writeAsStringSync(job);
      return d;
    }

    make('1000000000000001', job: '{"title":"One","mode":"studio","song":"/x/One.mp3","quality":{"done":true,"seconds":61.0,"took":9.5,"sung":0.4,"doubt":0.1,"agree":[{"name":"A","db":20.5}]}}');
    make('1000000000000002', job: '{"title":"Two","mode":"high","song":"/x/Two.mp3"}');
    final half = make('1000000000000003', whole: false);
    final s = Splitter(const Engine('', ''), PretendModels(dir, {melBand}))..bringBack(songs);
    expect([for (final j in s.jobs) j.title], ['Two', 'One']);
    expect((s.jobs.last.mode, s.jobs.last.quality!.seconds), (Mode.studio, 61.0));
    expect(s.jobs.last.quality!.agree, {'A': 20.5});
    expect(half.existsSync(), isTrue, reason: 'another window may be working on it');
    s.remove(s.jobs.first);
    expect(Directory('${songs.path}/1000000000000002').existsSync(), isFalse);
  });
}
