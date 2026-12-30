// The window at several sizes: nothing may stick out, and what matters is said. SHOTS=<dir> draws them.
import 'dart:io';
import 'dart:ui' as ui;

import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:owo_splitter/core/models.dart';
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
      final key = GlobalKey();
      await t.pumpWidget(RepaintBoundary(key: key, child: SplitterApp(home: Home(splitter: s, door: _Door(s), songs: Directory('/nowhere'), addresses: const ['192.168.1.24']))));
      await t.runAsync(() => precacheImage(const AssetImage('assets/icon/app_icon.png'), key.currentContext!));
      await t.pump(const Duration(milliseconds: 400));
      expect(t.takeException(), isNull);
      expect(find.text('192.168.1.24'), findsOneWidget);
      Future<void> shot(String n) async {
        final dir = Platform.environment['SHOTS'];
        if (dir == null) return;
        await t.runAsync(() async {
          final i = await (key.currentContext!.findRenderObject()! as RenderRepaintBoundary).toImage();
          File('$dir/$n.png').writeAsBytesSync((await i.toByteData(format: ui.ImageByteFormat.png))!.buffer.asUint8List());
        });
      }

      await shot('${name}_high');
      // What is not clearly allowed is said before anything is fetched.
      await t.tap(find.text('Studio').first);
      await t.pump(const Duration(milliseconds: 400));
      expect(find.textContaining('Studio needs a download, once: 1010 MB'), findsOneWidget);
      await t.ensureVisible(find.text('Fetch'));
      await t.tap(find.text('Fetch'));
      await t.pumpAndSettle(const Duration(milliseconds: 100), EnginePhase.sendSemanticsUpdate, const Duration(seconds: 3)).catchError((_) => 0);
      expect(t.takeException(), isNull);
      expect(find.textContaining('without any licence'), findsOneWidget);
      expect(find.textContaining('the licence is not clear'), findsOneWidget);
      await shot('${name}_licence');
      await t.tap(find.text('Not now'));
      await t.pump(const Duration(milliseconds: 500));
      expect(s.models.going(bsRoformer), isNull);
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
    final key = GlobalKey();
    await t.pumpWidget(RepaintBoundary(key: key, child: SplitterApp(home: Home(splitter: s, door: _Door(s), songs: Directory('/nowhere'), addresses: const ['192.168.1.24']))));
    await t.runAsync(() => precacheImage(const AssetImage('assets/icon/app_icon.png'), key.currentContext!));
    await t.pump(const Duration(milliseconds: 400));
    await t.runAsync(() async {
      final i = await (key.currentContext!.findRenderObject()! as RenderRepaintBoundary).toImage(pixelRatio: 2);
      File(page!).writeAsBytesSync((await i.toByteData(format: ui.ImageByteFormat.png))!.buffer.asUint8List());
    });
    await t.pumpWidget(const SizedBox());
  });
}
