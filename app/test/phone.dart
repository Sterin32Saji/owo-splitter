// The phone's side of the door, as AP-OWO speaks it.
import 'dart:io';
import 'dart:typed_data';

import 'package:crypto/crypto.dart';
import 'package:owo_splitter/link/secret.dart';
import 'package:owo_splitter/link/wire.dart';

class Refused implements Exception {
  Refused(this.what, [this.why]);
  final String what;
  final Object? why;
}

class TestPhone {
  String? id;
  Uint8List? key;
  static Map<String, Object?> _ok(Map<String, Object?> m) => m['no'] == null ? m : throw Refused('${m['no']}', m['why']);

  Future<(Wire, List)> pair(int port, String code) async {
    final w = Wire(await Socket.connect(InternetAddress.loopbackIPv4, port)), k = CodeKey(code);
    w.send({'v': wireVersion, 'what': 'split', 'a': base64Of(k.public), 'name': 'Test phone'});
    final a = _ok(await w.nextWords()), p = k.prove(cleanBytes(a['salt'], 16)!, cleanBytes(a['b'], 256)!);
    w.send({'proof': base64Of(p!)});
    final c = _ok(await w.nextWords()), got = k.open(cleanBytes(c['proof'], 32)!)!;
    id = '${c['id']}';
    key = named(got, 'known phone');
    w.lock(got, leads: false);
    return (w, (await w.nextWords())['modes'] as List);
  }

  Future<(Wire, List)> back(int port) async {
    final w = Wire(await Socket.connect(InternetAddress.loopbackIPv4, port)), n = randomBytes(16);
    w.send({'v': wireVersion, 'what': 'split', 'id': id, 'n': base64Of(n)});
    final a = _ok(await w.nextWords()), k = mac(key!, [n, cleanBytes(a['n'], 16)!]);
    if (!same(cleanBytes(a['proof'], 32)!, named(k, 'leader'))) throw Refused('false computer');
    w.send({'proof': base64Of(named(k, 'guest'))});
    w.lock(k, leads: false);
    return (w, (await w.nextWords())['modes'] as List);
  }

  final ticket = [for (final b in randomBytes(16)) b.toRadixString(16).padLeft(2, '0')].join();

  Future<(Uint8List, List<double>, String)> split(Wire w, File song, String mode, {void Function(double at)? told}) async {
    final b = song.readAsBytesSync();
    w.send({'do': 'split', 'mode': mode, 'ticket': ticket, 'song': SharedSong(id: 1, kind: 'wav', bytes: b.length, title: 'Song', artist: '', seconds: 3).toWire()});
    _ok(await w.nextWords());
    for (var i = 0; i < b.length; i += dataMost) {
      w.sendData(Uint8List.sublistView(b, i, i + dataMost > b.length ? b.length : i + dataMost));
      await w.flush();
    }
    return follow(w, told: told);
  }

  Future<(Uint8List, List<double>, String)> again(Wire w) {
    w.send({'do': 'again', 'ticket': ticket});
    return follow(w);
  }

  Future<(Uint8List, List<double>, String)> follow(Wire w, {void Function(double at)? told}) async {
    final at = <double>[];
    while (true) {
      final m = _ok(await w.nextWords(const Duration(seconds: 20)));
      if (m['halves'] is! int) {
        at.add((m['at'] as num).toDouble());
        told?.call(at.last);
        continue;
      }
      final got = BytesBuilder();
      while (got.length < (m['halves'] as int)) {
        got.add((await w.next()).data!);
      }
      final all = got.takeBytes();
      if ('${sha256.convert(all)}' != m['sum']) throw Refused('damaged');
      w.send({'do': 'got'});
      await w.finish();
      return (all, at, '${m['verdict']}');
    }
  }
}
