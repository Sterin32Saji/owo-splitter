// The same wire as AP-OWO's Play together (lib/together/wire.dart there): change both.
// What goes over the wire. Before both sides have shown that they know the code only a few small messages are read; after
// that every message carries a proof (HMAC-SHA256) over its number, so that none can be made up, changed or sent twice.
// The songs themselves are not hidden from the Wi-Fi, only protected against changes.
import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'secret.dart';

String base64Of(List<int> b) => base64.encode(b);

const usualPort = 47830, wireVersion = 1;
const _plainMost = 4096, _wordsMost = 32 * 1024, dataMost = 48 * 1024, _macLen = 16;

/// The connection ends: [why] is for tests, never for the person.
class WireError implements Exception {
  WireError(this.why);
  final String why;
  @override
  String toString() => 'WireError: $why';
}

/// Only devices of the same network: private, link-local and this one.
bool isNear(InternetAddress a) {
  if (a.isLoopback || a.isLinkLocal) return true;
  var b = a.rawAddress;
  if (b.length == 16 && b.take(10).every((x) => x == 0) && b[10] == 255 && b[11] == 255) b = b.sublist(12);
  if (b.length == 4) return b[0] == 10 || b[0] == 127 || (b[0] == 172 && b[1] >= 16 && b[1] < 32) || (b[0] == 192 && b[1] == 168) || (b[0] == 169 && b[1] == 254);
  return b[0] & 0xfe == 0xfc;
}

/// Text from another device: one line, no control or direction characters, not long.
String cleanText(Object? v, [int most = 120]) {
  if (v is! String) return '';
  final s = v.replaceAll(RegExp(r'[\x00-\x1f\x7f-\x9f\u200b-\u200f\u2028-\u202e\u2060-\u2069\ufeff]'), ' ').trim();
  return String.fromCharCodes(s.runes.take(most));
}

double? cleanNumber(Object? v, double from, double to) => v is num && v.isFinite && v >= from && v <= to ? v.toDouble() : null;
int? cleanInt(Object? v, int from, int to) => v is int && v >= from && v <= to ? v : null;
Uint8List? cleanBytes(Object? v, int length) {
  if (v is! String || v.length > length * 2) return null;
  try {
    final b = base64.decode(v);
    return b.length == length ? b : null;
  } catch (_) {
    return null;
  }
}

class WireFrame {
  WireFrame(this.words, this.data);
  final Map<String, Object?>? words;
  final Uint8List? data;
}

class Wire {
  Wire(this.socket) {
    try {
      socket.setOption(SocketOption.tcpNoDelay, true);
    } catch (_) {}
    // At the end of the line what has arrived is still read.
    _sub = socket.listen(_got, onError: (_) => close(), onDone: () {
      _ended = true;
      _take();
    }, cancelOnError: true);
    unawaited(socket.done.then((_) {}, onError: (_) => close()));
  }
  final Socket socket;
  late final StreamSubscription<Uint8List> _sub;
  Uint8List _data = Uint8List(0);
  int _at = 0;
  bool _ended = false;
  Completer<WireFrame>? _want;
  void Function(WireFrame f)? _on;
  VoidCallbackLike? onClosed;
  Uint8List? _in, _out;
  int _inN = 0, _outN = 0;
  bool closed = false;
  String? why;

  /// From here on every message is proven. [leads]: which of the two sides this is.
  void lock(List<int> key, {required bool leads}) {
    _in = named(key, leads ? 'guest to leader' : 'leader to guest');
    _out = named(key, leads ? 'leader to guest' : 'guest to leader');
    _inN = _outN = 0;
  }

  // What came in is taken apart only when somebody waits for it: the greeting changes the rules between two messages that may
  // arrive in one piece, and a phone that writes slowly must not be flooded.
  void _got(Uint8List d) {
    if (closed) return;
    _data = _at == _data.length ? d : (BytesBuilder(copy: false)..add(Uint8List.sublistView(_data, _at))..add(d)).takeBytes();
    _at = 0;
    _take();
    if (!closed && !_sub.isPaused && _data.length - _at > 4 * dataMost) _sub.pause();
  }

  void _take() {
    try {
      while (!closed && (_on != null || _want != null) && _data.length - _at >= 4) {
        final len = ByteData.sublistView(_data, _at).getUint32(0);
        if (len < 1 || len > (_in == null ? _plainMost : dataMost + 1 + _macLen)) throw WireError('size $len');
        if (_data.length - _at - 4 < len) break;
        final f = Uint8List.sublistView(_data, _at + 4, _at + 4 + len);
        _at += 4 + len;
        _frame(f);
      }
    } on WireError catch (e) {
      close(e.why);
    } catch (_) {
      close('broken');
    }
    if (_ended && !closed && (_on != null || _want != null)) close();
    if (!closed && _sub.isPaused && _data.length - _at < 2 * dataMost) _sub.resume();
  }

  void _frame(Uint8List f) {
    var body = f;
    if (_in != null) {
      if (f.length < 1 + _macLen) throw WireError('short');
      body = Uint8List.sublistView(f, 0, f.length - _macLen);
      if (!same(Uint8List.sublistView(f, f.length - _macLen), Uint8List.sublistView(mac(_in!, [_number(_inN++), body]), 0, _macLen))) throw WireError('proof');
    }
    final rest = Uint8List.sublistView(body, 1);
    final WireFrame out;
    if (body[0] == 1) {
      if (_in == null) throw WireError('early data');
      out = WireFrame(null, rest);
    } else if (body[0] == 0) {
      if (rest.length > _wordsMost) throw WireError('long');
      final w = jsonDecode(utf8.decode(rest));
      if (w is! Map<String, Object?>) throw WireError('words');
      out = WireFrame(w, null);
    } else {
      throw WireError('kind');
    }
    if (_on != null) {
      _on!(out);
    } else {
      final w = _want!;
      _want = null;
      w.complete(out);
    }
  }

  static Uint8List _number(int n) => (ByteData(8)..setUint64(0, n)).buffer.asUint8List();

  /// The next message, for the greeting and for fetching a song.
  Future<WireFrame> next([Duration wait = const Duration(seconds: 10)]) {
    if (closed) return Future.error(WireError(why ?? 'closed'));
    final c = _want = Completer<WireFrame>();
    scheduleMicrotask(_take);
    return c.future.timeout(wait, onTimeout: () {
      close('late');
      throw WireError('late');
    });
  }

  Future<Map<String, Object?>> nextWords([Duration wait = const Duration(seconds: 10)]) async => (await next(wait)).words ?? (throw WireError('data'));

  void listen(void Function(WireFrame f) f) {
    _on = f;
    _take();
  }

  void _send(int kind, List<int> rest) {
    if (closed) return;
    final body = Uint8List(1 + rest.length)
      ..[0] = kind
      ..setRange(1, 1 + rest.length, rest);
    final proof = _out == null ? Uint8List(0) : Uint8List.sublistView(mac(_out!, [_number(_outN++), body]), 0, _macLen);
    final f = Uint8List(4 + body.length + proof.length);
    ByteData.sublistView(f).setUint32(0, body.length + proof.length);
    f.setRange(4, 4 + body.length, body);
    f.setRange(4 + body.length, f.length, proof);
    try {
      socket.add(f);
    } catch (_) {
      close();
    }
  }

  void send(Map<String, Object?> words) => _send(0, utf8.encode(jsonEncode(words)));
  void sendData(List<int> d) => _send(1, d);

  /// Waits until the network has taken what was sent.
  Future<void> flush() async {
    try {
      await socket.flush();
    } catch (_) {
      close();
    }
  }

  /// Ends it after what was sent has gone out.
  Future<void> finish() async {
    await flush().timeout(const Duration(seconds: 2), onTimeout: () {});
    close();
  }

  void close([String? because]) {
    if (closed) return;
    closed = true;
    why = because;
    unawaited(_sub.cancel());
    socket.destroy();
    _want?.completeError(WireError(because ?? 'closed'));
    _want = null;
    onClosed?.call();
  }
}

typedef VoidCallbackLike = void Function();

/// A song that is handed over: only sound that every device reads with the same reader of the engine, so that the same
/// place is the same moment everywhere.
class SharedSong {
  const SharedSong({required this.id, required this.kind, required this.bytes, required this.title, required this.artist, required this.seconds, this.path = ''});
  final int id, bytes;
  final String kind, title, artist, path;
  final double seconds;
  static const kinds = {'mp3', 'flac', 'wav'}, most = 700 * 1024 * 1024;

  /// The path never leaves the phone.
  Map<String, Object?> toWire() => {'id': id, 'kind': kind, 'bytes': bytes, 'title': cleanText(title), 'artist': cleanText(artist), 'seconds': seconds};
  static SharedSong? fromWire(Object? m) {
    if (m is! Map) return null;
    final id = cleanInt(m['id'], 1, 0x7fffffff), b = cleanInt(m['bytes'], 44, most), s = cleanNumber(m['seconds'], 0, 86400), k = m['kind'];
    if (id == null || b == null || s == null || k is! String || !kinds.contains(k)) return null;
    return SharedSong(id: id, kind: k, bytes: b, title: cleanText(m['title']), artist: cleanText(m['artist']), seconds: s);
  }

  /// What a file really is, by its first bytes. Null: it has to be made into WAV first.
  static String? kindOf(List<int> b) {
    if (b.length < 12) return null;
    bool at(int i, String s) => String.fromCharCodes(b.sublist(i, i + s.length)) == s;
    if (at(0, 'fLaC')) return 'flac';
    if (at(0, 'RIFF') && at(8, 'WAVE')) return 'wav';
    // An MPEG frame of layer III (AAC begins alike, with the layer 0).
    if (at(0, 'ID3') || (b[0] == 0xff && b[1] & 0xe0 == 0xe0 && b[1] & 0x06 == 0x02 && b[1] & 0x18 != 0x08)) return 'mp3';
    return null;
  }
}
