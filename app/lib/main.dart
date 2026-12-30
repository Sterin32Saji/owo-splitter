import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:material_ui/material_ui.dart';
import 'package:path_provider/path_provider.dart';

import 'core/models.dart';
import 'core/player.dart';
import 'core/splitter.dart';
import 'link/door.dart';
import 'ui/home.dart';
import 'ui/look.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  LicenseRegistry.addLicense(() async* {
    yield const LicenseEntryWithLineBreaks(['stems.cpp, ggml'], 'The separation library: stems.cpp, MIT License, Copyright (c) 2026 ath (tinycrops), portions Copyright (c) 2026 betweentwomidnights. It uses ggml, MIT License, Copyright (c) 2023-2026 The ggml authors.\n\nThe full texts lie beside the app and in its repository.');
    for (final m in Mode.studio.models) {
      yield LicenseEntryWithLineBreaks([m.name], 'Trained model by ${m.by}. ${m.licence}\n\n${m.page}');
    }
  });
  final dir = await getApplicationSupportDirectory(), sep = Platform.pathSeparator;
  // Songs of phones that were left by a computer that went off in the middle.
  final phones = Directory('${dir.path}${sep}from_phones');
  if (phones.existsSync()) phones.deleteSync(recursive: true);
  final known = File('${dir.path}${sep}phones.json');
  final models = ModelStore(Directory('${dir.path}${sep}models')), splitter = Splitter(Engine.beside(), models);
  final door = Door(splitter, phones, known: known.existsSync() ? phonesFromText(known.readAsStringSync()) : const [], keep: (all) async {
    dir.createSync(recursive: true);
    known.writeAsStringSync(phonesToText(all), flush: true);
    if (!Platform.isWindows) await Process.run('chmod', ['600', known.path]);
  });
  final songs = Directory('${dir.path}${sep}songs');
  splitter.bringBack(songs);
  runApp(SplitterApp(home: Home(splitter: splitter, door: door, player: Player(Player.beside()), songs: songs)));
  try {
    await door.open();
  } catch (e) {
    debugPrint('door: $e'); // the window says that phones cannot connect; everything else works
  }
}

class SplitterApp extends StatelessWidget {
  const SplitterApp({super.key, required this.home});
  final Widget home;
  @override
  Widget build(BuildContext context) => MaterialApp(title: 'OWO Splitter', debugShowCheckedModeBanner: false, theme: owoTheme(), home: home);
}
