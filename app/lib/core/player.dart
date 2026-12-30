// The player: music and voice in step, each with its own volume (engine/src/play.cpp).
import 'dart:async';
import 'dart:ffi';
import 'dart:io';
import 'dart:isolate';

import 'package:ffi/ffi.dart';
import 'package:flutter/foundation.dart';

class _Lib {
  _Lib(String path) : _l = DynamicLibrary.open(path);
  final DynamicLibrary _l;
  late final load = _l.lookupFunction<Void Function(Pointer<Utf8>, Pointer<Utf8>, Double), void Function(Pointer<Utf8>, Pointer<Utf8>, double)>('op_load');
  late final play = _l.lookupFunction<Void Function(Int32), void Function(int)>('op_play');
  late final seek = _l.lookupFunction<Void Function(Double), void Function(double)>('op_seek');
  late final mix = _l.lookupFunction<Void Function(Float, Float, Float), void Function(double, double, double)>('op_mix');
  late final loop = _l.lookupFunction<Void Function(Double, Double), void Function(double, double)>('op_loop');
  late final at = _l.lookupFunction<Double Function(), double Function()>('op_at');
  late final length = _l.lookupFunction<Double Function(), double Function()>('op_length');
  late final state = _l.lookupFunction<Int32 Function(), int Function()>('op_state');
  late final close = _l.lookupFunction<Void Function(), void Function()>('op_close');
  late final peaks = _l.lookupFunction<Double Function(Pointer<Utf8>, Pointer<Float>, Int32), double Function(Pointer<Utf8>, Pointer<Float>, int)>('op_peaks');
  late final save = _l.lookupFunction<Int32 Function(Pointer<Utf8>, Float, Pointer<Utf8>, Float, Pointer<Utf8>), int Function(Pointer<Utf8>, double, Pointer<Utf8>, double, Pointer<Utf8>)>('op_save');
}

T _names<T>(List<String> l, T Function(List<Pointer<Utf8>>) f) {
  final p = [for (final s in l) s.toNativeUtf8()];
  try {
    return f(p);
  } finally {
    p.forEach(malloc.free);
  }
}

/// The picture of a sound: its loudest point in each of equal parts.
class Peaks {
  const Peaks(this.all, this.seconds);
  final Float32List all;
  final double seconds;
}

/// The three ways to listen; the two volumes can also stand anywhere between.
enum Hear {
  original('Original', 1, 1),
  karaoke('Karaoke', 1, 0),
  singer('Voice only', 0, 1);

  const Hear(this.title, this.music, this.voice);
  final String title;
  final double music, voice;
}

class Player extends ChangeNotifier {
  Player(this.path);

  static String beside() {
    final dir = File(Platform.resolvedExecutable).parent.path;
    return Platform.isWindows ? '$dir\\owo-play.dll' : (Platform.isMacOS ? '$dir/../Frameworks/owo-play.dylib' : '$dir/lib/owo-play.so');
  }

  final String path;
  _Lib? _open;
  _Lib get _lib => _open ??= _Lib(path);

  /// What lies in it: the files.
  String? of, _voiceFile;
  bool playing = false;

  /// Every few milliseconds while it plays; the rest of the window does not need to be drawn again for it.
  final at = ValueNotifier<double>(0);
  double length = 0, music = 1, voice = 1, loud = 1;
  (double, double)? loop;
  double? loopFrom;
  String? why;
  Timer? _clock;
  int _seekLeft = 0;

  bool get apart => _voiceFile != null;
  Hear? get hear => Hear.values.where((h) => h.music == music && h.voice == voice).firstOrNull;

  /// [voiceFile] null: the song as it is, nothing taken apart yet. When only that changes, the place in the song stays.
  void open(String song, {String? voiceFile, required double seconds, bool stay = false}) {
    if (of == song && _voiceFile == voiceFile) return;
    final from = stay ? at.value : 0.0, on = stay && playing;
    try {
      _names([song, voiceFile ?? ''], (p) => _lib.load(p[0], p[1], from));
    } catch (e) {
      debugPrint('player: $e');
      why = 'The player is missing. Please install the app again.';
      return notifyListeners();
    }
    of = song;
    _voiceFile = voiceFile;
    length = seconds;
    at.value = from;
    loop = null;
    loopFrom = null;
    why = null;
    playing = false;
    _mix();
    if (on) toggle();
    notifyListeners();
  }

  void _mix() => _open?.mix(music, apart ? voice : 0, loud * loud);

  void toggle([bool? on]) {
    if (of == null) return;
    playing = on ?? !playing;
    why = null;
    _lib.play(playing ? 1 : 0);
    _clock?.cancel();
    _clock = playing ? Timer.periodic(const Duration(milliseconds: 33), (_) => _look()) : null;
    notifyListeners();
  }

  void _look() {
    if (_seekLeft > 0) {
      _seekLeft--; // the worker is on its way there
    } else {
      at.value = _lib.at();
    }
    final s = _lib.state(), n = _lib.length();
    if (n > 0 && (n - length).abs() > 0.05) {
      length = n;
      notifyListeners();
    }
    if (s & 12 != 0) {
      why = s & 4 != 0 ? 'This file cannot be played.' : 'No sound comes out: this computer offers no speaker or headphones.';
    } else if (s & 2 == 0) {
      return;
    }
    playing = false;
    _clock?.cancel();
    notifyListeners();
  }

  void seek(double s) {
    if (of == null) return;
    at.value = s.clamp(0, length);
    _seekLeft = 3;
    _lib.seek(at.value);
  }

  void set({double? music, double? voice, double? loud}) {
    this.music = music ?? this.music;
    this.voice = voice ?? this.voice;
    this.loud = loud ?? this.loud;
    _mix();
    notifyListeners();
  }

  void listen(Hear h) => set(music: h.music, voice: h.voice);

  /// First press: from here. Second: to here, and round it goes. Third: on through the song.
  void repeat() {
    final now = at.value;
    if (loop != null) {
      loop = null;
      loopFrom = null;
      _lib.loop(0, 0);
    } else if (loopFrom == null || now <= loopFrom! + 0.5) {
      loopFrom = now;
    } else {
      loop = (loopFrom!, now);
      _lib.loop(loopFrom!, now);
      _seekLeft = 3;
    }
    notifyListeners();
  }

  void shut() {
    _clock?.cancel();
    playing = false;
    of = null;
    _voiceFile = null;
    _open?.close();
  }

  /// The person took the song away: its files must not be held open.
  void letGo(String dir) {
    if (of?.startsWith(dir) ?? false) {
      shut();
      notifyListeners();
    }
  }

  Future<Peaks?> peaks(String file, {int n = 1600}) {
    final lib = path;
    return Isolate.run(() {
      final p = malloc<Float>(n);
      try {
        final s = _names([file], (f) => _Lib(lib).peaks(f[0], p, n));
        return s < 0 ? null : Peaks(Float32List.fromList(p.asTypedList(n)), s);
      } catch (_) {
        return null;
      } finally {
        malloc.free(p);
      }
    });
  }

  /// Null when it is saved, otherwise the sentence to show.
  Future<String?> save(String musicFile, double music, String voiceFile, double voice, String to) async {
    final lib = path;
    final r = await Isolate.run(() => _names([musicFile, voiceFile, to], (f) => _Lib(lib).save(f[0], music, f[1], voice, f[2])));
    return switch (r) { 0 => null, -1 => 'The files of this song cannot be read any more.', _ => 'It could not be saved there. Is there enough free space?' };
  }
}
