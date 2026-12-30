// The door for phones in the same network. A phone shows once that it knows the six digits on this screen; after that it has a key of
// its own and comes in without them. Every message is proven (wire.dart). Nothing here is reachable from the internet, and a phone can
// only hand over a song and take its two halves back: no file of this computer can be asked for.
import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:crypto/crypto.dart';
import 'package:flutter/foundation.dart';

import '../core/models.dart';
import '../core/splitter.dart';
import 'secret.dart';
import 'wire.dart';

class KnownPhone {
  KnownPhone(this.id, this.name, this.key);
  final String id;
  String name;
  final Uint8List key;
}

/// A song of a phone that is being worked on, or done and not fetched yet. The phone may go away in between: people put it in their pocket.
class _Held {
  _Held(this.phone, this.job);
  final String phone;
  final SplitJob job;
  Timer? _end;
}

class Door extends ChangeNotifier {
  Door(this.splitter, this.folder, {required this.keep, List<KnownPhone> known = const []}) : phones = [...known];
  final Splitter splitter;

  /// Songs from phones lie here while they are worked on.
  final Directory folder;
  final Future<void> Function(List<KnownPhone> all) keep;
  final List<KnownPhone> phones;
  CodeLock _lock = CodeLock(newCode());
  String get code => _lock.code;
  ServerSocket? _server;
  int? get port => _server?.port;
  int _wrong = 0, _bad = 0, _knocking = 0;

  /// After eight wrong codes in a row every further try waits this long: guessing six digits would then take weeks.
  static Duration slow = const Duration(seconds: 5);
  final Set<String> here = {};
  final Set<Wire> _wires = {};
  final Map<String, _Held> _held = {};

  /// How long a result waits for its phone.
  static const waits = Duration(hours: 12);
  static const most = 700 * 1024 * 1024;

  Future<void> open({int port = usualPort, InternetAddress? on}) async {
    for (final p in [port, if (port != 0) ...[port + 1, port + 2, 0]]) {
      try {
        _server = await ServerSocket.bind(on ?? InternetAddress.anyIPv4, p);
        break;
      } catch (_) {
        if (p == 0) rethrow;
      }
    }
    _server!.listen((s) => unawaited(_knock(s)), onError: (_) {});
    notifyListeners();
  }

  Future<void> shut() async {
    await _server?.close();
    _server = null;
    for (final h in _held.values) {
      h._end?.cancel();
    }
    for (final w in [..._wires]) {
      w.close();
    }
  }

  Future<void> forget(KnownPhone p) async {
    phones.remove(p);
    await keep(phones);
    notifyListeners();
  }

  void freshCode() {
    _lock = CodeLock(newCode());
    _wrong = 0;
    notifyListeners();
  }

  Future<void> _knock(Socket s) async {
    if (_knocking >= 8 || !isNear(s.remoteAddress)) return s.destroy();
    _knocking++;
    final w = Wire(s);
    _wires.add(w);
    KnownPhone? p;
    try {
      try {
        final hello = await w.nextWords(const Duration(seconds: 6));
        if (hello['v'] != wireVersion || hello['what'] != 'split') {
          w.send({'no': 'version'});
          return await w.finish();
        }
        p = hello['id'] == null ? await _login(w, hello) : await _return(w, hello);
      } finally {
        _knocking--;
      }
      if (p == null) return;
      here.add(p.id);
      notifyListeners();
      await _serve(w, p);
    } catch (e) {
      if (e is! WireError) debugPrint('door: $e');
    } finally {
      w.close();
      _wires.remove(w);
      if (p != null) {
        here.remove(p.id);
        notifyListeners();
      }
    }
  }

  Future<KnownPhone?> _login(Wire w, Map<String, Object?> hello) async {
    if (_bad >= 8) await Future<void>.delayed(slow);
    final lock = _lock, theirs = cleanBytes(hello['a'], 256), a = theirs == null ? null : lock.answer(theirs);
    if (a == null) return null;
    w.send({'salt': base64Of(lock.salt), 'b': base64Of(a.public)});
    final proof = cleanBytes((await w.nextWords())['proof'], 32);
    final key = proof == null || !identical(lock, _lock) ? null : a.open(proof);
    if (key == null) {
      w.send({'no': 'code'});
      _bad++;
      if (++_wrong >= 8) freshCode();
      await w.finish();
      return null;
    }
    _bad = 0;
    // Each code opens once: who reads it over somebody's shoulder later has nothing.
    freshCode();
    final p = KnownPhone(sha256.convert(randomBytes(16)).toString().substring(0, 16), cleanText(hello['name'], 40), named(key, 'known phone'));
    if (p.name.isEmpty) p.name = 'Phone';
    w.send({'id': p.id, 'proof': base64Of(a.proof)});
    w.lock(key, leads: true);
    phones.add(p);
    await keep(phones);
    return p;
  }

  Future<KnownPhone?> _return(Wire w, Map<String, Object?> hello) async {
    final n1 = cleanBytes(hello['n'], 16);
    KnownPhone? p;
    for (final k in phones) {
      if (k.id == hello['id']) p = k;
    }
    if (p == null || n1 == null) {
      w.send({'no': 'gone'});
      await w.finish();
      return null;
    }
    final n2 = randomBytes(16), key = mac(p.key, [n1, n2]);
    w.send({'n': base64Of(n2), 'proof': base64Of(named(key, 'leader'))});
    final proof = cleanBytes((await w.nextWords())['proof'], 32);
    if (proof == null || !same(proof, named(key, 'guest'))) return null;
    w.lock(key, leads: true);
    return p;
  }

  Map<String, Object?> _state() => {
        'modes': [
          for (final m in Mode.values)
            if (splitter.models.ready(m)) m.name
        ]
      };

  Future<void> _serve(Wire w, KnownPhone p) async {
    w.send(_state());
    while (!w.closed) {
      final ask = await w.nextWords(const Duration(minutes: 10));
      if (ask['do'] == 'state') {
        w.send(_state());
      } else {
        if (ask['do'] == 'split') await _split(w, p, ask);
        if (ask['do'] == 'again') {
          final h = _held[ask['ticket']];
          h == null || h.phone != p.id ? await _no(w, 'ticket') : await _follow(w, '${ask['ticket']}', h);
        }
        return; // one song, one connection
      }
    }
  }

  static Future<void> _no(Wire w, String what, [String? why]) {
    w.send({'no': what, 'why': ?why});
    return w.finish();
  }

  Future<void> _split(Wire w, KnownPhone p, Map<String, Object?> ask) async {
    final song = SharedSong.fromWire(ask['song']), ticket = ask['ticket'];
    Mode? mode;
    for (final m in Mode.values) {
      if (m.name == ask['mode']) mode = m;
    }
    if (song == null || mode == null || song.bytes > most || song.seconds > 1800 || ticket is! String || !RegExp(r'^[0-9a-f]{32}$').hasMatch(ticket) || _held.containsKey(ticket)) return _no(w, 'song');
    if (_held.values.where((h) => h.phone == p.id).length >= 5) return _no(w, 'busy');
    if (!splitter.models.ready(mode)) return _no(w, 'models');
    final dir = Directory('${folder.path}/${sha256.convert(randomBytes(16)).toString().substring(0, 20)}')..createSync(recursive: true);
    final file = File('${dir.path}/song.${song.kind}');
    _Held? h;
    try {
      w.send({'yes': true});
      final out = await file.open(mode: FileMode.write);
      try {
        for (var got = 0; got < song.bytes;) {
          final d = (await w.next(const Duration(seconds: 30))).data;
          if (d == null || (got += d.length) > song.bytes) throw WireError('song');
          await out.writeFrom(d);
        }
      } finally {
        await out.close();
      }
      h = _held[ticket] = _Held(p.id, splitter.add(SplitJob(title: song.title.isEmpty ? 'Song from a phone' : song.title, song: file.path, mode: mode, dir: dir, fromPhone: true)));
    } finally {
      if (h == null && dir.existsSync()) dir.deleteSync(recursive: true);
    }
    await _follow(w, ticket, h);
  }

  /// Songs of phones do not stay here.
  void _drop(String ticket) {
    final h = _held.remove(ticket);
    if (h == null) return;
    h._end?.cancel();
    splitter.remove(h.job);
  }

  /// Tells the phone how far its song is and hands over the result. When the line ends before that, the work goes on.
  Future<void> _follow(Wire w, String ticket, _Held h) async {
    h._end?.cancel();
    final j = h.job, left = Completer<void>();
    void tell() => w.send({'at': j.at, 'stage': j.stage});
    j.addListener(tell);
    tell();
    // The phone says one thing more: that it has everything, or that it is no longer wanted. (A line that ends is only noticed while
    // somebody waits for the next message.)
    unawaited(w.nextWords(const Duration(hours: 12)).then<void>((m) {
      if (m['do'] == 'got' || m['do'] == 'stop') _drop(ticket);
    }, onError: (_) {}).whenComplete(left.complete));
    // Also when nothing changes for long, so that the phone knows that this computer is still here.
    final pulse = Timer.periodic(const Duration(seconds: 5), (_) => tell());
    try {
      await Future.any([j.ended, left.future]);
    } finally {
      pulse.cancel();
      j.removeListener(tell);
    }
    try {
      if (left.isCompleted) return;
      if (j.state != JobState.done) {
        _drop(ticket);
        return await _no(w, 'failed', j.error ?? 'Stopped on the computer.');
      }
      final f = await File(j.halves).open(), q = j.quality!;
      try {
        final n = await f.length();
        w.send({'halves': n, 'sum': '${await sha256.bind(File(j.halves).openRead()).first}', 'verdict': q.verdict, 'took': q.took});
        for (var at = 0; at < n && !w.closed && _held.containsKey(ticket);) {
          final b = await f.read(dataMost);
          if (b.isEmpty) break;
          at += b.length;
          w.sendData(b);
          await w.flush();
        }
      } finally {
        await f.close();
      }
      await left.future.timeout(const Duration(minutes: 2), onTimeout: () {});
    } finally {
      if (_held.containsKey(ticket)) h._end = Timer(waits, () => _drop(ticket));
    }
  }
}

/// Kept as text; the file is readable by this user only.
String phonesToText(List<KnownPhone> l) => jsonEncode([for (final p in l) {'id': p.id, 'name': p.name, 'key': base64Of(p.key)}]);
List<KnownPhone> phonesFromText(String s) {
  try {
    return [
      for (final m in jsonDecode(s) as List)
        if (m is Map && m['id'] is String && cleanBytes(m['key'], 32) != null) KnownPhone(m['id'] as String, cleanText(m['name'], 40), cleanBytes(m['key'], 32)!)
    ];
  } catch (_) {
    return [];
  }
}
