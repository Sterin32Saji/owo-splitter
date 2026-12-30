// The trained models: what each is, where it comes from, under which terms, and how it is fetched once and checked.
import 'dart:async';
import 'dart:io';
import 'dart:isolate';

import 'package:crypto/crypto.dart';
import 'package:flutter/foundation.dart';

class VoiceModel {
  const VoiceModel({required this.id, required this.name, required this.by, required this.file, required this.repo, required this.bytes, required this.sum, required this.trust, required this.licence, this.open = true});
  final String id, name, by, file, repo, sum, licence;
  final int bytes;

  /// How much it counts when several are blended (engine/src/blend.h).
  final double trust;

  /// False: its makers named no licence. It is never fetched before the person has read that and agreed.
  final bool open;
  Uri get url => Uri.parse('https://huggingface.co/$repo/resolve/main/$file');
  Uri get page => Uri.parse('https://huggingface.co/$repo');
}

const melBand = VoiceModel(
    id: 'melband',
    name: 'Mel-Band RoFormer',
    by: 'Kimberley Jensen',
    file: 'mel_band_roformer_kim-0.2B-v1.0-F16.gguf',
    repo: 'thepatch/mel-band-roformer-kim-GGUF',
    bytes: 456987072,
    sum: '096e097b66367654c9b909979a55cf873a7a4d784f4599d4754ff420492ee139',
    trust: 1.1,
    licence: 'MIT, stated by its maker.');
const bsRoformer = VoiceModel(
    id: 'bsroformer',
    name: 'BS-RoFormer',
    by: 'viperx',
    file: 'bs_roformer_viperx_317-0.2B-v1.0-F32.gguf',
    repo: 'thepatch/bs-roformer-viperx-317-GGUF',
    bytes: 639074304,
    sum: '57425b20ea63d886bcecf8e59a1374613d4a4bb81373262f9e7463d718c02162',
    trust: 1.1,
    open: false,
    licence: 'Its maker published it without any licence. Nobody has said what you may do with it.');
const demucs = VoiceModel(
    id: 'demucs',
    name: 'Demucs v4 (fine-tuned)',
    by: 'Alexandre Défossez, Meta',
    file: 'htdemucs_ft-4x42M-v1.0-F16.gguf',
    repo: 'thepatch/htdemucs-GGUF',
    bytes: 420284832,
    sum: 'a3eb551fbdcd55f8f01a43984445e1675398b56d7fba3cba84f0b669c3da228a',
    trust: 0.3, // clearly weaker in docs/QUALITY.md: a third opinion, not an equal one
    open: false,
    licence: 'The program is MIT. For the trained model its maker wrote that the licence is not clear, because part of the music it learned from was meant for research.');

enum Mode {
  high('High quality', 'One strong model. Right for most songs.', [melBand]),
  studio('Studio', 'Three models listen to the same song and are compared and blended, and you see where they disagree. For hard songs. Takes much longer.', [melBand, bsRoformer, demucs]);

  const Mode(this.title, this.about, this.models);
  final String title, about;
  final List<VoiceModel> models;
}

class ModelStore extends ChangeNotifier {
  ModelStore(this.dir);
  final Directory dir;
  final Map<String, double> _going = {};
  final Set<String> _stop = {};
  final Map<String, String> why = {};

  /// Tests put in a source of their own.
  @visibleForTesting
  Uri Function(VoiceModel m) from = (m) => m.url;

  File fileOf(VoiceModel m) => File('${dir.path}/${m.file}');
  bool has(VoiceModel m) {
    final f = fileOf(m);
    return f.existsSync() && f.lengthSync() == m.bytes;
  }

  bool ready(Mode mode) => mode.models.every(has);
  double? going(VoiceModel m) => _going[m.id];
  void stop(VoiceModel m) => _stop.add(m.id);

  Future<void> remove(VoiceModel m) async {
    if (fileOf(m).existsSync()) await fileOf(m).delete();
    notifyListeners();
  }

  /// Fetches it, going on where an earlier try ended. True: it is here and whole.
  Future<bool> fetch(VoiceModel m) async {
    if (has(m)) return true;
    if (_going.containsKey(m.id)) return false;
    _going[m.id] = 0;
    _stop.remove(m.id);
    why.remove(m.id);
    notifyListeners();
    final part = File('${fileOf(m).path}.part'), c = HttpClient()..connectionTimeout = const Duration(seconds: 15);
    try {
      dir.createSync(recursive: true);
      var have = part.existsSync() ? part.lengthSync() : 0;
      if (have > m.bytes) {
        part.deleteSync();
        have = 0;
      }
      if (have < m.bytes) {
        final q = await c.getUrl(from(m));
        if (have > 0) q.headers.set(HttpHeaders.rangeHeader, 'bytes=$have-');
        final r = await q.close().timeout(const Duration(seconds: 30));
        if (r.statusCode != 200 && r.statusCode != 206) throw _Say('The download page answered with an error (${r.statusCode}). Please try again later.');
        if (r.statusCode == 200) have = 0;
        // Written by hand: a sink answers a broken connection with a mistake of its own when it is closed.
        final out = await part.open(mode: have == 0 ? FileMode.write : FileMode.append);
        try {
          var shown = 0.0;
          await for (final b in r.timeout(const Duration(seconds: 40))) {
            if (_stop.contains(m.id)) throw const _Say(null);
            have += b.length;
            if (have > m.bytes) throw const _Say('The download was larger than expected, so it was stopped.');
            await out.writeFrom(b);
            if (have / m.bytes - shown > 0.002) {
              _going[m.id] = shown = have / m.bytes;
              notifyListeners();
            }
          }
        } finally {
          await out.close();
        }
      }
      if (part.lengthSync() != m.bytes) throw const _Say('The connection ended early. Try again: it goes on where it stopped.');
      _going[m.id] = 1;
      notifyListeners();
      if (await _sumOf(part.path) != m.sum) {
        part.deleteSync();
        throw const _Say('The download did not match its fingerprint, so it was not kept.');
      }
      part.renameSync(fileOf(m).path);
      return true;
    } on _Say catch (e) {
      if (e.text != null) why[m.id] = e.text!;
    } on FileSystemException {
      why[m.id] = 'It could not be saved. Is there enough free space?';
    } catch (_) {
      why[m.id] = 'Check your connection and try again. It goes on where it stopped.';
    } finally {
      c.close(force: true);
      _going.remove(m.id);
      notifyListeners();
    }
    return false;
  }
}

Future<String> _sumOf(String path) => Isolate.run(() async => '${await sha256.bind(File(path).openRead()).first}');

class _Say implements Exception {
  const _Say(this.text);
  final String? text;
}
