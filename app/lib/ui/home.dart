// The one window: which quality, the songs, and the phone. Everything is seen at once on a wide window; on a narrow one it is one column.
import 'dart:async';
import 'dart:io';

import 'package:desktop_drop/desktop_drop.dart';
import 'package:file_selector/file_selector.dart';
import 'package:material_ui/material_ui.dart';
import 'package:url_launcher/url_launcher.dart';

import '../core/models.dart';
import '../core/splitter.dart';
import '../link/door.dart';
import '../link/wire.dart';
import 'look.dart';

const songKinds = ['wav', 'flac', 'mp3'];

class Home extends StatefulWidget {
  const Home({super.key, required this.splitter, required this.door, required this.songs, this.addresses});
  final Splitter splitter;
  final Door door;
  final Directory songs;

  /// Tests: what this computer is called in its network.
  final List<String>? addresses;
  @override
  State<Home> createState() => _HomeState();
}

class _HomeState extends State<Home> {
  Mode _mode = Mode.high;
  bool _over = false;
  String? _why;
  late List<String> _addresses = widget.addresses ?? const [];
  Timer? _look;
  ModelStore get _models => widget.splitter.models;

  @override
  void initState() {
    super.initState();
    if (widget.addresses == null) {
      unawaited(_find());
      _look = Timer.periodic(const Duration(seconds: 15), (_) => unawaited(_find())); // the Wi-Fi may change
    }
  }

  @override
  void dispose() {
    _look?.cancel();
    super.dispose();
  }

  Future<void> _find() async {
    try {
      final all = await NetworkInterface.list(type: InternetAddressType.IPv4);
      bool real(String n) => !RegExp(r'^(utun|tun|ppp|docker|veth|br-|vmnet|vEthernet|virbr|bridge)', caseSensitive: false).hasMatch(n);
      final found = [
        for (final i in all.where((i) => real(i.name)))
          for (final a in i.addresses)
            if (isNear(a) && !a.isLinkLocal) a.address
      ];
      if (mounted && '$found' != '$_addresses') setState(() => _addresses = found);
    } catch (_) {
      // shown as "no network"
    }
  }

  void _take(List<String> paths) {
    final good = [for (final p in paths) if (songKinds.contains(p.split('.').last.toLowerCase()) && FileSystemEntity.isFileSync(p)) p];
    setState(() => _why = good.length == paths.length ? null : 'Only WAV, FLAC and MP3 files can be used.');
    if (good.isEmpty) return;
    if (!_models.ready(_mode)) return setState(() => _why = 'Fetch what ${_mode.title} needs first, then drop the song again.');
    for (final p in good) {
      final name = p.split(Platform.pathSeparator).last, stamp = DateTime.now().microsecondsSinceEpoch;
      widget.splitter.add(SplitJob(title: name.substring(0, name.lastIndexOf('.')), song: p, mode: _mode, dir: Directory('${widget.songs.path}${Platform.pathSeparator}$stamp')));
    }
  }

  Future<void> _choose() async {
    final f = await openFiles(acceptedTypeGroups: [const XTypeGroup(label: 'Songs', extensions: songKinds, uniformTypeIdentifiers: ['public.audio'])]);
    if (mounted && f.isNotEmpty) _take([for (final x in f) x.path]);
  }

  /// What is not clearly allowed is said before it is fetched, not in small print.
  Future<void> _fetch() async {
    final need = [for (final m in _mode.models) if (!_models.has(m)) m], unsure = [for (final m in need) if (!m.open) m];
    if (unsure.isNotEmpty) {
      final yes = await showDialog<bool>(
        context: context,
        builder: (context) => AlertDialog(
          title: Text('Before you fetch them', style: display(20)),
          content: SizedBox(
            width: 460,
            child: SingleChildScrollView(
              child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.start, children: [
                Text('It is not clear what these trained models may be used for:', style: body(14)),
                for (final m in unsure) ...[
                  const SizedBox(height: 14),
                  Text(m.name, style: body(14, w: 700)),
                  Text(m.licence, style: body(13, color: C.dim)),
                  TextButton(onPressed: () => launchUrl(m.page), child: const Text('Open its page')),
                ],
                const SizedBox(height: 14),
                Text('High quality works without them: its model is free to use.', style: body(13, color: C.dim)),
              ]),
            ),
          ),
          actions: [
            TextButton(onPressed: () => Navigator.pop(context, false), child: const Text('Not now')),
            FilledButton(onPressed: () => Navigator.pop(context, true), child: const Text('Fetch them')),
          ],
        ),
      );
      if (yes != true) return;
    }
    for (final m in need) {
      if (!await _models.fetch(m)) break;
    }
  }

  @override
  Widget build(BuildContext context) => Scaffold(
        body: DropTarget(
          onDragEntered: (_) => setState(() => _over = true),
          onDragExited: (_) => setState(() => _over = false),
          onDragDone: (d) {
            setState(() => _over = false);
            _take([for (final f in d.files) f.path]);
          },
          child: ListenableBuilder(
            listenable: Listenable.merge([widget.splitter, _models, widget.door]),
            builder: (context, _) => LayoutBuilder(builder: (context, box) {
              final wide = box.maxWidth >= 900;
              final left = [_head(), const SizedBox(height: 24), _modes(box.maxWidth >= 620), if (!_models.ready(_mode)) ...[const SizedBox(height: 14), _needs()], const SizedBox(height: 14), _drop(), const SizedBox(height: 24), ..._songs()];
              return SingleChildScrollView(
                padding: const EdgeInsets.all(28),
                child: Center(
                  child: ConstrainedBox(
                    constraints: const BoxConstraints(maxWidth: 1180),
                    child: wide
                        ? Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
                            Expanded(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: left)),
                            const SizedBox(width: 24),
                            SizedBox(width: 330, child: _phone()),
                          ])
                        : Column(crossAxisAlignment: CrossAxisAlignment.start, children: [...left, const SizedBox(height: 14), _phone()]),
                  ),
                ),
              );
            }),
          ),
        ),
      );

  Widget _head() => Row(children: [
        ClipRRect(borderRadius: BorderRadius.circular(12), child: Image.asset('assets/icon/app_icon.png', width: 48, height: 48, excludeFromSemantics: true)),
        const SizedBox(width: 14),
        Expanded(
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text('OWO Splitter', style: display(26)),
            Text('The singer and the music, apart. On this computer, never uploaded.', style: body(14, color: C.dim)),
          ]),
        ),
        IconButton(tooltip: 'Licences', onPressed: () => showLicensePage(context: context, applicationName: 'OWO Splitter'), icon: const Icon(Icons.info_outline_rounded, color: C.dim)),
      ]);

  Widget _modes(bool beside) {
    Widget card(Mode m) => Semantics(
          button: true,
          selected: _mode == m,
          child: InkWell(
            borderRadius: BorderRadius.circular(18),
            onTap: () => setState(() {
              _mode = m;
              _why = null;
            }),
            child: Panel(
              lit: _mode == m,
              child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Icon(_mode == m ? Icons.radio_button_checked_rounded : Icons.radio_button_off_rounded, color: _mode == m ? C.volt : C.dim, size: 22),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                    Text(m.title, style: body(16, w: 700)),
                    const SizedBox(height: 4),
                    Text(m.about, style: body(13, color: C.dim)),
                    const SizedBox(height: 8),
                    Text(m.models.map((x) => x.name).join('  +  '), style: body(12, color: C.faint)),
                  ]),
                ),
              ]),
            ),
          ),
        );
    if (!beside) return Column(children: [card(Mode.high), const SizedBox(height: 12), card(Mode.studio)]);
    return IntrinsicHeight(child: Row(crossAxisAlignment: CrossAxisAlignment.stretch, children: [Expanded(child: card(Mode.high)), const SizedBox(width: 12), Expanded(child: card(Mode.studio))]));
  }

  Widget _needs() {
    final need = [for (final m in _mode.models) if (!_models.has(m)) m];
    VoiceModel? now;
    for (final m in need) {
      if (_models.going(m) != null) now = m;
    }
    final why = [for (final m in need) ?_models.why[m.id]].firstOrNull, at = now == null ? 0.0 : _models.going(now)!;
    return Panel(
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Text(now == null ? '${_mode.title} needs a download, once: ${sizeOf(need.fold(0, (s, m) => s + m.bytes))}' : (at >= 1 ? 'Checking ${now.name}' : 'Fetching ${now.name}, ${(at * 100).floor()}%'), style: body(15, w: 700)),
        const SizedBox(height: 10),
        if (now != null) ...[
          LinearProgressIndicator(value: at, minHeight: 6, borderRadius: BorderRadius.circular(3), backgroundColor: C.high),
          const SizedBox(height: 6),
          TextButton(onPressed: () => _models.stop(now!), child: const Text('Pause')),
        ] else ...[
          if (why != null) Padding(padding: const EdgeInsets.only(bottom: 10), child: Text(why, style: body(13, color: C.amber, w: 600))),
          FilledButton.icon(onPressed: _fetch, icon: const Icon(Icons.download_rounded, size: 20), label: Text(why == null ? 'Fetch' : 'Try again')),
        ],
      ]),
    );
  }

  Widget _drop() => Semantics(
        button: true,
        child: InkWell(
          borderRadius: BorderRadius.circular(18),
          onTap: _choose,
          child: AnimatedContainer(
            duration: const Duration(milliseconds: 160),
            width: double.infinity,
            padding: const EdgeInsets.symmetric(vertical: 34, horizontal: 20),
            decoration: BoxDecoration(color: _over ? C.raised : C.surface, borderRadius: BorderRadius.circular(18), border: Border.all(color: _over ? C.volt : C.line, width: _over ? 2 : 1)),
            child: Column(children: [
              Icon(Icons.library_music_rounded, size: 34, color: _over ? C.volt : C.text),
              const SizedBox(height: 10),
              Text('Drop songs here, or click to choose', textAlign: TextAlign.center, style: body(16, w: 700)),
              const SizedBox(height: 4),
              Text(_why ?? 'WAV, FLAC or MP3, up to half an hour each', textAlign: TextAlign.center, style: body(13, color: _why == null ? C.dim : C.amber, w: _why == null ? 500 : 600)),
            ]),
          ),
        ),
      );

  List<Widget> _songs() => [
        if (widget.splitter.jobs.isNotEmpty) Text('Songs', style: display(20)),
        for (final j in widget.splitter.jobs) Padding(padding: const EdgeInsets.only(top: 12), child: JobCard(j, key: ObjectKey(j), onRemove: () => widget.splitter.remove(j))),
      ];

  Widget _phone() {
    final d = widget.door, port = d.port;
    return Panel(
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Row(children: [const Icon(Icons.phone_iphone_rounded, color: C.lilac), const SizedBox(width: 10), Expanded(child: Text('Use it from AP-OWO', style: display(18)))]),
        const SizedBox(height: 10),
        if (port == null || _addresses.isEmpty)
          Text(port == null ? 'Phones cannot connect: this computer did not open its door. Restart the app.' : 'Join the same Wi-Fi as your phone. This computer is in no network now.', style: body(14, color: C.amber))
        else ...[
          Text('On the phone: Karaoke, High quality or Studio, then type these two.', style: body(14, color: C.dim)),
          const SizedBox(height: 16),
          Text('Address', style: body(12, color: C.faint)),
          for (final a in _addresses.take(3)) SelectableText(port == usualPort ? a : '$a:$port', style: display(20)),
          const SizedBox(height: 12),
          Text('Code', style: body(12, color: C.faint)),
          Semantics(label: d.code.split('').join(' '), excludeSemantics: true, child: SelectableText('${d.code.substring(0, 3)} ${d.code.substring(3)}', style: display(34, color: C.volt))),
          const SizedBox(height: 6),
          Text('It works once; a new one follows. Afterwards the phone is known.', style: body(12, color: C.dim)),
        ],
        if (d.phones.isNotEmpty) ...[
          const Divider(height: 30, color: C.line),
          for (final p in d.phones)
            Row(children: [
              Icon(Icons.circle, size: 10, color: d.here.contains(p.id) ? C.volt : C.line),
              const SizedBox(width: 10),
              Expanded(child: Text(d.here.contains(p.id) ? '${p.name}, connected' : p.name, style: body(14), overflow: TextOverflow.ellipsis)),
              TextButton(onPressed: () => d.forget(p), child: const Text('Forget')),
            ]),
        ],
      ]),
    );
  }
}

class JobCard extends StatelessWidget {
  const JobCard(this.job, {super.key, required this.onRemove});
  final SplitJob job;
  final VoidCallback onRemove;

  Future<void> _save(BuildContext context, String from, String what) async {
    final to = await getSaveLocation(suggestedName: '${job.title} ($what).wav', acceptedTypeGroups: [const XTypeGroup(label: 'WAV', extensions: ['wav'])]);
    if (to == null) return;
    String said = 'Saved.';
    try {
      await File(from).copy(to.path);
    } catch (_) {
      said = 'It could not be saved there. Is there enough free space?';
    }
    if (context.mounted) ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(said)));
  }

  @override
  Widget build(BuildContext context) => ListenableBuilder(
        listenable: job,
        builder: (context, _) {
          final q = job.quality, done = job.state == JobState.done, going = !job.over;
          return Panel(
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Row(children: [
                Expanded(child: Text(job.title, style: body(15, w: 700), overflow: TextOverflow.ellipsis)),
                const SizedBox(width: 10),
                Text(job.fromPhone ? '${job.mode.title}, for a phone' : job.mode.title, style: body(12, color: C.faint)),
              ]),
              const SizedBox(height: 8),
              if (going) ...[
                LinearProgressIndicator(value: job.state == JobState.waiting ? 0 : job.at, minHeight: 6, borderRadius: BorderRadius.circular(3), backgroundColor: C.high),
                Row(children: [
                  Expanded(child: Text('${job.stage}  ${(job.at * 100).floor()}%${job.on == 'CPU' ? '  (without a graphics chip this is slow)' : ''}', style: body(13, color: C.dim))),
                  TextButton(onPressed: job.stop, child: const Text('Stop')),
                ]),
              ] else if (done && q != null) ...[
                Text('${q.verdict} Made in ${timeOf(q.took)}.', style: body(13, color: C.dim)),
                if (q.agree.length > 1 && q.sung >= 0.01)
                  for (final a in q.agree.entries)
                    Padding(
                      padding: const EdgeInsets.only(top: 8),
                      child: Semantics(
                        label: '${a.key}: ${a.value.toStringAsFixed(1)} decibels from the result',
                        excludeSemantics: true,
                        child: Row(children: [
                          Expanded(child: Text(a.key, style: body(12, color: C.dim), overflow: TextOverflow.ellipsis)),
                          const SizedBox(width: 10),
                          Expanded(child: LinearProgressIndicator(value: (a.value / 30).clamp(0.02, 1), minHeight: 6, borderRadius: BorderRadius.circular(3), backgroundColor: C.high, color: C.lilac)),
                          const SizedBox(width: 10),
                          SizedBox(width: MediaQuery.textScalerOf(context).scale(60), child: Text('${a.value.toStringAsFixed(1)} dB', textAlign: TextAlign.right, style: body(12, color: C.dim))),
                        ]),
                      ),
                    ),
                if (q.agree.length > 1 && q.sung >= 0.01) Padding(padding: const EdgeInsets.only(top: 6), child: Text('How near each model was to the blend. It does not say how good it sounds.', style: body(12, color: C.faint))),
                const SizedBox(height: 12),
                Wrap(spacing: 10, runSpacing: 10, children: [
                  FilledButton.icon(onPressed: () => _save(context, job.music, 'music'), icon: const Icon(Icons.music_note_rounded, size: 18), label: const Text('Save the music')),
                  OutlinedButton.icon(onPressed: () => _save(context, job.voice, 'voice'), icon: const Icon(Icons.mic_rounded, size: 18), label: const Text('Save the voice')),
                  OutlinedButton(onPressed: () => launchUrl(Uri.file(job.music)), child: const Text('Listen')),
                  TextButton(onPressed: onRemove, child: const Text('Remove')),
                ]),
              ] else
                Row(children: [Expanded(child: Text(job.state == JobState.stopped ? 'Stopped.' : job.error ?? 'It did not work.', style: body(13, color: C.amber, w: 600))), TextButton(onPressed: onRemove, child: const Text('Remove'))]),
            ]),
          );
        },
      );
}
