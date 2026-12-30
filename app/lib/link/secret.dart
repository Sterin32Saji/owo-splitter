// The same as in AP-OWO (lib/together/secret.dart there): change both.
// Who knows the code may join. The code has six digits, so it is never used as a key: somebody who listens on the Wi-Fi
// could try all of them at home. SRP-6a (RFC 5054, the 2048-bit group, SHA-256) turns it into a strong key for this one
// connection, shows both sides that the other knows the code, and leaves a stranger one guess for each time he asks.
import 'dart:convert';
import 'dart:math' as math;
import 'dart:typed_data';

import 'package:crypto/crypto.dart';

final _n = BigInt.parse(
    'AC6BDB41324A9A9BF166DE5E1389582FAF72B6651987EE07FC3192943DB56050A37329CBB4A099ED8193E0757767A13DD52312AB4B03310DCD7F48A9DA04FD50E8083969EDB767B0'
    'CF6095179A163AB3661A05FBD5FAAAE82918A9962F0B93B855F97993EC975EEAA80D740ADBF4FF747359D041D5C33EA71D281E446B14773BCA97B43A23FB801676BD207A436C6481'
    'F1D2B9078717461A5B9D32E688F87748544523B524B0D57D5EA77A2775D2ECFA032CFBDBF52FB3786160279004E57AE6AF874E7303CE53299CCC041C7BC308D82A5698F3A8D0C382'
    '71AE35F8E9DBFBB694B5C803D89F7AE435DE236D525F54759B65E372FCD68EF20FA7111F9E4AFF73',
    radix: 16);
final _g = BigInt.two;
const _len = 256;
final _rnd = math.Random.secure();

Uint8List randomBytes(int n) => Uint8List.fromList([for (var i = 0; i < n; i++) _rnd.nextInt(256)]);
String newCode() => [for (var i = 0; i < 6; i++) _rnd.nextInt(10)].join();

Uint8List _bytes(BigInt v) {
  final out = Uint8List(_len);
  final s = v.toRadixString(16).padLeft(_len * 2, '0');
  for (var i = 0; i < _len; i++) {
    out[i] = int.parse(s.substring(i * 2, i * 2 + 2), radix: 16);
  }
  return out;
}

BigInt _int(List<int> b) => b.isEmpty ? BigInt.zero : BigInt.parse([for (final x in b) x.toRadixString(16).padLeft(2, '0')].join(), radix: 16);
Uint8List _hash(List<List<int>> parts) => Uint8List.fromList(sha256.convert([for (final p in parts) ...p]).bytes);
Uint8List mac(List<int> key, List<List<int>> parts) => Uint8List.fromList(Hmac(sha256, key).convert([for (final p in parts) ...p]).bytes);
Uint8List named(List<int> key, String what) => mac(key, [utf8.encode(what)]);

/// Compares without telling by its time where the first difference lies.
bool same(List<int> a, List<int> b) {
  if (a.length != b.length) return false;
  var d = 0;
  for (var i = 0; i < a.length; i++) {
    d |= a[i] ^ b[i];
  }
  return d == 0;
}

final _k = _int(_hash([_bytes(_n), _bytes(_g)]));
BigInt _x(List<int> salt, String code) => _int(_hash([salt, _hash([utf8.encode('ap-owo:$code')])]));

/// A number from the other side, or null when it is none that may be used.
BigInt? _public(List<int> b) {
  if (b.length != _len) return null;
  final v = _int(b);
  return v % _n == BigInt.zero || v >= _n ? null : v;
}

/// The leading phone's side of one code.
class CodeLock {
  CodeLock(this.code) : salt = randomBytes(16) {
    _v = _g.modPow(_x(salt, code), _n);
  }
  final String code;
  final Uint8List salt;
  late final BigInt _v;

  /// For one that knocks: my number, and what makes the key of it. Null: its number is not allowed.
  LockAnswer? answer(List<int> theirs) {
    final a = _public(theirs);
    if (a == null) return null;
    final b = _int(randomBytes(32)), mine = (_k * _v + _g.modPow(b, _n)) % _n, pub = _bytes(mine);
    final u = _int(_hash([theirs, pub]));
    if (u == BigInt.zero || mine == BigInt.zero) return null;
    final key = _hash([_bytes((a * _v.modPow(u, _n)).modPow(b, _n))]);
    return LockAnswer._(pub, key, mac(key, [utf8.encode('guest'), theirs, pub, salt]));
  }
}

class LockAnswer {
  LockAnswer._(this.public, this._key, this._want);
  final Uint8List public, _key, _want;

  /// The key, if the other side showed that it knows the code.
  Uint8List? open(List<int> proof) => same(proof, _want) ? _key : null;
  Uint8List get proof => mac(_key, [utf8.encode('leader'), _want]);
}

/// The side that typed the code.
class CodeKey {
  CodeKey(this.code) : _a = _int(randomBytes(32)) {
    public = _bytes(_g.modPow(_a, _n));
  }
  final String code;
  final BigInt _a;
  late final Uint8List public;
  Uint8List? _made, _proof;

  /// What to send back to show that the code is known. Null: the other side's number is not allowed.
  Uint8List? prove(List<int> salt, List<int> theirs) {
    final b = _public(theirs);
    final u = _int(_hash([public, theirs]));
    if (b == null || u == BigInt.zero || salt.length != 16) return null;
    final x = _x(salt, code);
    final s = ((b - _k * _g.modPow(x, _n)) % _n).modPow(_a + u * x, _n);
    _made = _hash([_bytes(s)]);
    return _proof = mac(_made!, [utf8.encode('guest'), public, theirs, salt]);
  }

  /// The key, if the leading phone knows the code as well.
  Uint8List? open(List<int> proof) => _made != null && same(proof, mac(_made!, [utf8.encode('leader'), _proof!])) ? _made : null;
}
