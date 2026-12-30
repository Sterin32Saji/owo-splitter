// The window at several sizes: nothing may stick out, and what matters is said. SHOTS=<dir> draws them.
import 'dart:io';
import 'dart:math' as math;
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:owo_splitter/core/models.dart';
import 'package:owo_splitter/core/player.dart';
import 'package:owo_splitter/core/splitter.dart';
import 'package:owo_splitter/link/door.dart';
import 'package:owo_splitter/main.dart';
import 'package:owo_splitter/ui/home.dart';

class _Models extends ModelStore {
  _Models(this.have) : super(Directory('/nowhere'));
  final Set<VoiceModel> have;
  @override
  bool has(VoiceModel m) => have.contains(m);
}

class _Door extends Door {
  _Door(Splitter s) : super(s, Directory('/nowhere'), keep: (_) async {}, known: [KnownPhone('a', 'iPhone 13', Uint8List(32))]);
  @override
  int? get port => 47830;
}

/// Without a sound card.
class _Player extends Player {
  _Player() : super('') {
    length = 215;
    at.value = 71;
    listen(Hear.karaoke);
  }
  final said = <String>[];
  @override
  bool get apart => true;
  @override
  void toggle([bool? on]) {
    playing = on ?? !playing;
    said.add(playing ? 'play' : 'pause');
    notifyListeners();
  }

  @override
  void seek(double s) => at.value = s.clamp(0, length);
}

Peaks _peaks() => Peaks(Float32List.fromList([for (var i = 0; i < 1600; i++) (0.25 + 0.5 * math.sin(i * 0.02).abs() * (0.4 + 0.6 * math.sin(i * 1.7).abs())) * (i % 400 < 24 ? 0.2 : 1)]), 215);

void main() {
  setUpAll(() async {
    for (final f in ['Inter', 'SpaceGrotesk']) {
      await (FontLoader(f)..addFont(rootBundle.load('assets/fonts/$f.ttf'))).load();
    }
    final icons = File('${Platform.environment['FLUTTER_ROOT']}/bin/cache/artifacts/material_fonts/MaterialIcons-Regular.otf');
    if (icons.existsSync()) await (FontLoader('MaterialIcons')..addFont(Future.value(ByteData.sublistView(icons.readAsBytesSync())))).load();
  });
  for (final (name, size, scale) in [('wide', const Size(1240, 860), 1.0), ('narrow', const Size(420, 1500), 1.0), ('large_text', const Size(760, 1500), 1.6)]) {
    testWidgets('the window, $name', (t) async {
      t.view
        ..physicalSize = size
        ..devicePixelRatio = 1;
      t.platformDispatcher.textScaleFactorTestValue = scale;
      addTearDown(t.view.reset);
      addTearDown(t.platformDispatcher.clearTextScaleFactorTestValue);
      final s = Splitter(const Engine('', ''), _Models({melBand}));
      SplitJob job(String title, Mode m) => SplitJob(title: title, song: '', mode: m, dir: Directory('/nowhere'));
      s.jobs.addAll([
        job('A song with quite a long name that will not fit in one line of a small window', Mode.high)
          ..state = JobState.working
          ..at = 0.42
          ..stage = 'Mel-Band RoFormer is listening'
          ..on = 'CPU',
        job('Demo song', Mode.studio)
          ..state = JobState.done
          ..quality = const Quality(agree: {'Mel-Band RoFormer': 21.4, 'BS-RoFormer': 23.0, 'Demucs v4 (fine-tuned)': 11.2}, doubt: 0.05, sung: 0.6, took: 154, seconds: 200),
        job('Broken', Mode.high)
          ..state = JobState.failed
          ..error = 'This song cannot be read. WAV, FLAC and MP3 work.',
      ]);
      final key = GlobalKey(), p = _Player()..of = '/nowhere/music.wav';
      await t.pumpWidget(RepaintBoundary(key: key, child: SplitterApp(home: Home(splitter: s, door: _Door(s), player: p, peaks: _peaks(), songs: Directory('/nowhere'), addresses: const ['192.168.1.24']))));
      await t.runAsync(() => precacheImage(const AssetImage('assets/icon/app_icon.png'), key.currentContext!));
      await t.pump(const Duration(milliseconds: 400));
      expect(t.takeException(), isNull);
      Future<void> shot(String n) async {
        final dir = Platform.environment['SHOTS'];
        if (dir == null) return;
        await t.runAsync(() async {
          final i = await (key.currentContext!.findRenderObject()! as RenderRepaintBoundary).toImage();
          File('$dir/${name}_$n.png').writeAsBytesSync((await i.toByteData(format: ui.ImageByteFormat.png))!.buffer.asUint8List());
        });
      }

      Future<void> press(Finder f) async {
        await t.ensureVisible(f);
        await t.pump();
        await t.tap(f);
        await t.pump(const Duration(milliseconds: 400));
        expect(t.takeException(), isNull);
      }

      Future<void> back() async {
        if (name != 'wide') await press(find.byTooltip('All songs'));
      }

      // The song that is being worked on.
      await shot('working');
      expect(find.textContaining('42%'), findsWidgets);
      await back();
      if (name != 'wide') await shot('list');
      // The one that is done: play, pause, compare, mix.
      await press(find.text('Demo song').first);
      await shot('done');
      await press(find.byIcon(Icons.play_arrow_rounded));
      await press(find.byIcon(Icons.pause_rounded).last);
      expect(p.said, ['play', 'pause']);
      await press(find.text('Original'));
      expect((p.music, p.voice), (1, 1));
      expect(find.textContaining('My mix'), findsNothing);
      await press(find.text('Voice only'));
      expect((p.music, p.voice), (0, 1));
      p.set(music: 0.6, voice: 0.3);
      await t.pump();
      expect(find.textContaining('My mix'), findsOneWidget);
      await press(find.text('How each model did'));
      await shot('mix');
      await t.sendKeyEvent(LogicalKeyboardKey.space);
      await t.sendKeyEvent(LogicalKeyboardKey.digit2);
      expect((p.said.last, p.hear), ('play', Hear.karaoke));
      await back();
      await press(find.text('Broken').first);
      expect(find.text('Try again'), findsOneWidget);
      await back();
      // The phone's code.
      await press(find.text('Connect your phone'));
      expect(find.text('192.168.1.24'), findsOneWidget);
      await shot('phone');
      await t.tapAt(const Offset(4, 4));
      await t.pump(const Duration(milliseconds: 400));
      // What is not clearly allowed is said before anything is fetched.
      await press(find.text('Studio').first);
      expect(find.textContaining('One download first, 1010 MB'), findsOneWidget);
      await press(find.text('Fetch'));
      expect(find.textContaining('without any licence'), findsOneWidget);
      expect(find.textContaining('the licence is not clear'), findsOneWidget);
      await shot('licence');
      await press(find.text('Not now'));
      expect(s.models.going(bsRoformer), isNull);
      // Nothing here yet.
      s.jobs.clear();
      await t.pumpWidget(const SizedBox());
      await t.pumpWidget(RepaintBoundary(key: key, child: SplitterApp(home: Home(splitter: s, door: _Door(s), player: p, songs: Directory('/nowhere'), addresses: const ['192.168.1.24']))));
      await t.pump(const Duration(milliseconds: 400));
      expect(find.textContaining('Drop songs here'), findsOneWidget);
      await shot('first');
      await t.pumpWidget(const SizedBox());
    });
  }

  // The picture of the download page (docs/img/app.webp): PAGE=<file> flutter test test/home_test.dart
  final page = Platform.environment['PAGE'];
  testWidgets('the picture of the page', skip: page == null, (t) async {
    t.view
      ..physicalSize = const Size(2360, 1480)
      ..devicePixelRatio = 2;
    addTearDown(t.view.reset);
    final s = Splitter(const Engine('', ''), _Models({...Mode.studio.models}));
    s.jobs.addAll([
      SplitJob(title: 'My second song', song: '', mode: Mode.high, dir: Directory('/nowhere'), fromPhone: true)
        ..state = JobState.working
        ..at = 0.62
        ..stage = 'Mel-Band RoFormer is listening'
        ..on = 'MTL0',
      SplitJob(title: 'My first song', song: '', mode: Mode.high, dir: Directory('/nowhere'))
        ..state = JobState.done
        ..quality = const Quality(agree: {'Mel-Band RoFormer': 0}, doubt: 0, sung: 0.6, took: 262, seconds: 215),
    ]);
    s.jobs.insert(0, s.jobs.removeLast());
    final key = GlobalKey(), p = _Player()
      ..of = '/nowhere/music.wav'
      ..playing = true;
    await t.pumpWidget(RepaintBoundary(key: key, child: SplitterApp(home: Home(splitter: s, door: _Door(s), player: p, peaks: _peaks(), songs: Directory('/nowhere'), addresses: const ['192.168.1.24']))));
    await t.runAsync(() => precacheImage(const AssetImage('assets/icon/app_icon.png'), key.currentContext!));
    await t.pump(const Duration(milliseconds: 400));
    await t.runAsync(() async {
      final i = await (key.currentContext!.findRenderObject()! as RenderRepaintBoundary).toImage(pixelRatio: 2);
      File(page!).writeAsBytesSync((await i.toByteData(format: ui.ImageByteFormat.png))!.buffer.asUint8List());
    });
    await t.pumpWidget(const SizedBox());
  });
}
