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

  Map<String, Object?> get kept => {'done': true, 'agree': [for (final a in agree.entries) {'name': a.key, 'db': a.value}], 'doubt': doubt, 'sung': sung, 'took': took, 'seconds': seconds};

  /// It compares the models with each other, so it says how sure they are, never how good it sounds. Empty: nothing to tell.
  String get verdict => sung < 0.01
      ? 'Nobody seems to sing here, so the music stayed as it was.'
      : agree.length < 2
      ? ''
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

/// Kinds a Mac opens by itself.
const applesOwn = ['m4a', 'aac', 'aif', 'aiff', 'caf'];
final songKinds = ['wav', 'flac', 'mp3', if (Platform.isMacOS) ...applesOwn];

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
  /// The song itself, kept beside its halves when it is a kind only this computer's system can open.
  String get opened => '${dir.path}/song.wav';
  bool paused = false;
  final _worked = Stopwatch();

  /// How long it will still take; null while nobody can know.
  double? get left => at < 0.04 || _worked.elapsedMilliseconds < 6000 ? null : _worked.elapsedMilliseconds / 1000 * (1 - at) / at;

  /// Windows has no such signal: there it can only be stopped.
  static bool get canPause => !Platform.isWindows;
  void pause() {
    if (state != JobState.working || !canPause) return;
    paused = !paused;
    _p?.kill(paused ? ProcessSignal.sigstop : ProcessSignal.sigcont);
    paused ? _worked.stop() : _worked.start();
    _tell();
  }

  /// Once more from the beginning, after it stopped or failed.
  void _again() {
    state = JobState.waiting;
    at = 0;
    stage = 'Waiting';
    error = quality = null;
    paused = false;
    _worked.reset();
  }

  Future<void> _keep() async {
    try {
      await File('${dir.path}/job.json').writeAsString(jsonEncode({'title': title, 'mode': mode.name, 'song': song, 'quality': quality?.kept}), flush: true);
    } catch (_) {
      // it is still here until the app is closed
    }
  }

  static SplitJob? _from(Directory d) {
    final j = File('${d.path}/job.json');
    if (!File('${d.path}/voice.wav').existsSync() || !File('${d.path}/music.wav').existsSync()) return null;
    Map m = const {};
    try {
      m = jsonDecode(j.readAsStringSync()) as Map;
    } catch (_) {
      if (DateTime.now().difference(d.statSync().modified).inMinutes < 30) return null; // perhaps being written by another window
    }
    final q = m['quality'];
    final when = d.statSync().modified;
    return SplitJob(
        title: m['title'] is String ? m['title'] as String : 'Song of ${when.day}.${when.month}.${when.year}',
        song: m['song'] is String ? m['song'] as String : '',
        mode: Mode.values.asNameMap()[m['mode']] ?? Mode.high,
        dir: d)
      ..state = JobState.done
      ..at = 1
      ..quality = (q is Map<String, Object?> ? Quality.from(q) : null);
  }

  bool get over => state.index >= JobState.done.index;
  var _end = Completer<void>();
  Future<void> get ended => _end.future;
  Process? _p;

  void _tell() => notifyListeners();
  void _finish(JobState s, [String? why]) {
    if (over) return;
    state = s;
    error = why;
    _worked.stop();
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

  /// The songs of earlier days, newest first. What was left half done by a computer that went off goes after a day.
  void bringBack(Directory songs) {
    if (!songs.existsSync()) return;
    final all = <SplitJob>[];
    for (final d in songs.listSync().whereType<Directory>()) {
      try {
        final j = SplitJob._from(d);
        if (j != null) {
          all.add(j);
        } else if (RegExp(r'^\d{16}$').hasMatch(d.path.split(Platform.pathSeparator).last) && DateTime.now().difference(d.statSync().modified).inHours > 24) {
          d.deleteSync(recursive: true);
        }
      } catch (_) {
        // not ours to open
      }
    }
    all.sort((a, b) => b.dir.path.compareTo(a.dir.path));
    jobs.addAll(all);
    notifyListeners();
  }

  void again(SplitJob j) {
    if (!j.over || j.fromPhone) return;
    j
      .._again()
      .._end = Completer<void>()
      .._tell();
    notifyListeners();
    unawaited(_next());
  }

  bool get working => jobs.any((j) => !j.over);

  void remove(SplitJob j) {
    j.stop();
    jobs.remove(j);
    // Only the folder that was made for this song; the song itself stays where it is.
    unawaited(_clear(j.dir));
    notifyListeners();
  }

  /// Windows lets no file go that is still open somewhere (the player, a line to a phone, the engine that is just ending): once more then.
  static Future<void> _clear(Directory d) async {
    for (var i = 0; i < 40; i++) {
      try {
        if (d.existsSync()) d.deleteSync(recursive: true);
        return;
      } on FileSystemException {
        await Future<void>.delayed(const Duration(milliseconds: 250));
      }
    }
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
      var song = j.song;
      if (Platform.isMacOS && applesOwn.contains(song.split('.').last.toLowerCase())) {
        final r = await Process.run('/usr/bin/afconvert', ['-f', 'WAVE', '-d', 'LEF32', song, j.opened]);
        if (r.exitCode != 0) return j._finish(JobState.failed, 'This song cannot be read. It may be protected, or damaged.');
        song = j.opened;
      }
      if (j.over) return;
      j._worked.start();
      final p = j._p = await Process.start(engine.program, [
        '--lib', engine.library, '--in', song, '--voice', j.voice, '--music', j.music, if (j.fromPhone) ...['--halves', j.halves], //
        for (final m in j.mode.models) ...['--model', '${m.name}:${m.trust}:${models.fileOf(m).path}'],
      ]);
      if (j.over) p.kill(ProcessSignal.sigkill);
      // A Mac that falls asleep would leave a phone waiting.
      if (Platform.isMacOS) unawaited(Process.start('/usr/bin/caffeinate', ['-i', '-w', '${p.pid}'], mode: ProcessStartMode.detached).then<void>((_) {}, onError: (_) {}));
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
        if (!j.fromPhone) await j._keep();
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
