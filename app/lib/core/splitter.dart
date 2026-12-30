// One song after the other through the separation program (engine/src/main.cpp). It runs as a program of its own: a graphics driver
// that falls over cannot take the app with it, and stopping is simply ending it.
import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter/foundation.dart';

import 'models.dart';

/// Where the program and its library lie.
class Engine {
  const Engine(this.program, this.library);
  final String program, library;
  bool get here => File(program).existsSync() && File(library).existsSync();

  static Engine beside([String? app]) {
    final dir = File(app ?? Platform.resolvedExecutable).parent.path;
    if (Platform.isWindows) return Engine('$dir\\owo-split.exe', '$dir\\stems.dll');
    if (Platform.isMacOS) return Engine('$dir/owo-split', '$dir/../Frameworks/libstems.dylib');
    return Engine('$dir/lib/owo-split', '$dir/lib/libstems.so');
  }
}

class Quality {
  const Quality({required this.agree, required this.doubt, required this.sung, required this.took, required this.seconds});

  /// How near each model is to the result, in dB.
  final Map<String, double> agree;

  /// 0..1: how much of the voice the models really disagreed about.
  final double doubt, sung, took, seconds;

  /// It compares the models with each other, so it says how sure they are, never how good it sounds.
  String get verdict => sung < 0.01
      ? 'Nobody seems to sing here, so the music stayed as it was.'
      : agree.length < 2
      ? 'Made by one model, so there is nothing to compare it with.'
      : doubt < 0.03
          ? 'The models agree almost everywhere.'
          : doubt < 0.12
              ? 'The models disagree in a few places. Listen to the loud parts.'
              : 'The models disagree often. This song is hard to separate: listen before you use it.';

  static Quality? from(Map<String, Object?> m) {
    double n(String k) => (m[k] as num?)?.toDouble() ?? 0;
    if (m['done'] != true) return null;
    return Quality(agree: {
      for (final a in (m['agree'] as List?) ?? const [])
        if (a is Map) '${a['name']}': (a['db'] as num).toDouble()
    }, doubt: n('doubt'), sung: n('sung'), took: n('took'), seconds: n('seconds'));
  }
}

enum JobState { waiting, working, done, failed, stopped }

class SplitJob extends ChangeNotifier {
  SplitJob({required this.title, required this.song, required this.mode, required this.dir, this.fromPhone = false});
  final String title, song;
  final Mode mode;
  final Directory dir;
  final bool fromPhone;
  JobState state = JobState.waiting;
  double at = 0;
  String stage = 'Waiting';
  String? error, on;
  Quality? quality;
  String get voice => '${dir.path}/voice.wav';
  String get music => '${dir.path}/music.wav';
  String get halves => '${dir.path}/halves.owovoc';
  bool get over => state.index >= JobState.done.index;
  final _end = Completer<void>();
  Future<void> get ended => _end.future;
  Process? _p;

  void _tell() => notifyListeners();
  void _finish(JobState s, [String? why]) {
    if (over) return;
    state = s;
    error = why;
    _tell();
    if (!_end.isCompleted) _end.complete();
  }

  void stop() {
    if (over) return;
    _p?.kill(ProcessSignal.sigkill);
    _finish(JobState.stopped);
  }
}

class Splitter extends ChangeNotifier {
  Splitter(this.engine, this.models);
  final Engine engine;
  final ModelStore models;
  final List<SplitJob> jobs = [];
  bool _busy = false;

  SplitJob add(SplitJob j) {
    jobs.insert(0, j);
    notifyListeners();
    unawaited(_next());
    return j;
  }

  void remove(SplitJob j) {
    j.stop();
    jobs.remove(j);
    // Only the folder that was made for this song; the song itself stays where it is.
    if (j.dir.existsSync()) j.dir.deleteSync(recursive: true);
    notifyListeners();
  }

  void stopAll() {
    for (final j in [...jobs]) {
      j.stop();
    }
  }

  Future<void> _next() async {
    if (_busy) return;
    _busy = true;
    try {
      while (true) {
        final j = jobs.lastWhere((j) => j.state == JobState.waiting, orElse: () => _none);
        if (identical(j, _none)) break;
        await _run(j);
        notifyListeners();
      }
    } finally {
      _busy = false;
    }
  }

  static final _none = SplitJob(title: '', song: '', mode: Mode.high, dir: Directory(''));

  Future<void> _run(SplitJob j) async {
    if (!models.ready(j.mode)) return j._finish(JobState.failed, 'The models for ${j.mode.title} are not here yet. Fetch them first.');
    j
      ..state = JobState.working
      ..stage = 'Opening the song'
      .._tell();
    try {
      j.dir.createSync(recursive: true);
      final p = j._p = await Process.start(engine.program, [
        '--lib', engine.library, '--in', j.song, '--voice', j.voice, '--music', j.music, '--halves', j.halves, //
        for (final m in j.mode.models) ...['--model', '${m.name}:${m.trust}:${models.fileOf(m).path}'],
      ]);
      if (j.over) p.kill(ProcessSignal.sigkill);
      unawaited(p.stderr.drain<void>());
      String? why;
      await for (final line in p.stdout.transform(const Utf8Decoder(allowMalformed: true)).transform(const LineSplitter())) {
        final Object? m;
        try {
          m = jsonDecode(line);
        } catch (_) {
          continue; // a driver that talks
        }
        if (m is! Map<String, Object?>) continue;
        if (m['error'] is String) why = m['error'] as String;
        if (m['at'] is num) j.at = (m['at'] as num).toDouble().clamp(j.at, 1.0);
        if (m['stage'] == 'model') {
          j.stage = '${m['name']} is listening';
          j.on = '${m['on']}';
        }
        if (m['stage'] == 'blend') j.stage = j.mode.models.length > 1 ? 'Comparing the models' : 'Finishing';
        j.quality = Quality.from(m) ?? j.quality;
        j._tell();
      }
      final code = await p.exitCode;
      if (code == 0 && j.quality != null) {
        j.at = 1;
        j._finish(JobState.done);
      } else {
        j._finish(JobState.failed, _plain(why));
      }
    } on ProcessException {
      j._finish(JobState.failed, 'The separation program is missing. Please install the app again.');
    } on FileSystemException {
      j._finish(JobState.failed, 'There is no place to save the result. Is there enough free space?');
    }
  }

  static String _plain(String? why) => switch (why) {
        null => 'The separation ended without a result. Close other large programs and try again.',
        'not enough memory' => 'This computer has not enough free memory for it. Close other programs, or choose High quality.',
        'cannot read the song' => 'This song cannot be read. WAV, FLAC and MP3 work.',
        _ => 'It did not work: $why.',
      };
}
