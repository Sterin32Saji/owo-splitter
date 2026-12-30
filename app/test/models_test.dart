import 'dart:io';

import 'package:crypto/crypto.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:owo_splitter/core/models.dart';

void main() {
  final data = List.generate(300000, (i) => i * 7 % 251);
  VoiceModel model({String? sum}) => VoiceModel(id: 'm', name: 'M', by: '', file: 'm.gguf', repo: 'x/y', bytes: data.length, sum: sum ?? '${sha256.convert(data)}', trust: 1, licence: '');
  late Directory dir;
  late HttpServer server;
  late ModelStore store;
  final asked = <String?>[];
  int? cut;
  setUp(() async {
    dir = Directory.systemTemp.createTempSync('models');
    asked.clear();
    cut = null;
    server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
    server.listen((q) async {
      final range = q.headers.value('range');
      asked.add(range);
      final from = range == null ? 0 : int.parse(range.split('=').last.split('-').first);
      if (range != null) q.response.statusCode = 206;
      if (cut != null) {
        final s = await q.response.detachSocket(writeHeaders: false);
        s.add('HTTP/1.1 200 OK\r\nContent-Length: ${data.length}\r\n\r\n'.codeUnits);
        s.add(data.sublist(0, cut));
        await s.flush();
        await s.close();
        return;
      }
      q.response.add(data.sublist(from));
      await q.response.close();
    });
    store = ModelStore(dir)..from = (_) => Uri.parse('http://127.0.0.1:${server.port}/m');
  });
  tearDown(() async {
    await server.close(force: true);
    dir.deleteSync(recursive: true);
  });

  test('a download that broke off goes on where it stopped', () async {
    final m = model();
    cut = 120000;
    expect(await store.fetch(m), isFalse);
    expect(store.why['m'], contains('goes on where it stopped'));
    cut = null;
    expect(await store.fetch(m), isTrue, reason: '${store.why}');
    expect(asked, [null, 'bytes=120000-']);
    expect(store.has(m), isTrue);
    expect(dir.listSync().length, 1);
  });

  test('a file with another fingerprint is not kept', () async {
    final m = model(sum: '0' * 64);
    expect(await store.fetch(m), isFalse);
    expect(store.why['m'], contains('fingerprint'));
    expect(dir.listSync(), isEmpty);
  });
}
