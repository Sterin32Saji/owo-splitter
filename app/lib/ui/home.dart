// The window: the songs on the left with what makes new ones, the chosen song large beside them. Narrow windows show one of the two.
import 'dart:async';
import 'dart:io';
import 'dart:ui' show AppExitResponse;

import 'package:desktop_drop/desktop_drop.dart';
import 'package:file_selector/file_selector.dart';
import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';
import 'package:url_launcher/url_launcher.dart';

import '../core/models.dart';
import '../core/player.dart';
import '../core/splitter.dart';
import '../link/door.dart';
import '../link/wire.dart';
import 'look.dart';
import 'song.dart';

class Home extends StatefulWidget {
  const Home({super.key, required this.splitter, required this.door, required this.player, required this.songs, this.addresses, this.peaks});
  final Splitter splitter;
  final Door door;
  final Player player;
  final Directory songs;

  /// Tests: what this computer is called in its network, and pictures instead of files.
  final List<String>? addresses;
  final Peaks? peaks;
  @override
  State<Home> createState() => _HomeState();
}

class _HomeState extends State<Home> {
  Mode _mode = Mode.high;
  bool _over = false;
  String? _why;
  SplitJob? _open;
  late List<String> _addresses = widget.addresses ?? const [];
  Timer? _look;
  late final AppLifecycleListener _life;
  ModelStore get _models => widget.splitter.models;
  Player get _p => widget.player;

  @override
  void initState() {
    super.initState();
    _life = AppLifecycleListener(onExitRequested: _leave);
    _open = widget.splitter.jobs.firstOrNull;
    if (widget.addresses == null) {
      unawaited(_find());
      _look = Timer.periodic(const Duration(seconds: 15), (_) => unawaited(_find())); // the Wi-Fi may change
    }
  }

  @override
  void dispose() {
    _look?.cancel();
    _life.dispose();
    super.dispose();
  }

  /// Hours of work are not thrown away by one key.
  Future<AppExitResponse> _leave() async {
    if (widget.splitter.working && mounted) {
      final yes = await showDialog<bool>(
          context: context,
          builder: (context) => AlertDialog(
                title: Text('A song is still being worked on', style: display(20)),
                content: Text('If you quit now, it has to start again from the beginning.', style: body(14)),
                actions: [
                  TextButton(onPressed: () => Navigator.pop(context, true), child: const Text('Quit anyway')),
                  FilledButton(onPressed: () => Navigator.pop(context, false), child: const Text('Keep working')),
                ],
              ));
      if (yes != true) return AppExitResponse.cancel;
    }
    widget.splitter.stopAll();
    _p.shut();
    return AppExitResponse.exit;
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

  static final _kinds = Platform.isMacOS ? 'MP3, M4A, WAV, FLAC or AIFF' : 'MP3, WAV or FLAC';

  void _take(List<String> paths) {
    final good = [for (final p in paths) if (songKinds.contains(p.split('.').last.toLowerCase()) && FileSystemEntity.isFileSync(p)) p];
    setState(() => _why = good.length == paths.length ? null : 'Only $_kinds files can be used.');
    if (good.isEmpty) return;
    if (!_models.ready(_mode)) return setState(() => _why = 'Get the download for ${_mode.title} first, then add the song again.');
    SplitJob? first;
    var stamp = DateTime.now().microsecondsSinceEpoch;
    for (final p in good) {
      final name = p.split(Platform.pathSeparator).last;
      final j = widget.splitter.add(SplitJob(title: name.substring(0, name.lastIndexOf('.')), song: p, mode: _mode, dir: Directory('${widget.songs.path}${Platform.pathSeparator}${stamp++}')));
      first ??= j;
    }
    // What is being listened to stays; otherwise the new song is shown.
    if (!_p.playing) _show(first);
  }

  void _show(SplitJob? j) => setState(() => _open = j);

  Future<void> _choose() async {
    final f = await openFiles(acceptedTypeGroups: [XTypeGroup(label: 'Songs', extensions: songKinds, uniformTypeIdentifiers: const ['public.audio'])]);
    if (mounted && f.isNotEmpty) _take([for (final x in f) x.path]);
  }

  Future<void> _remove(SplitJob j) async {
    if (j.state == JobState.done && !j.fromPhone) {
      final yes = await showDialog<bool>(
          context: context,
          builder: (context) => AlertDialog(
                title: Text('Remove this song?', style: display(20)),
                content: SizedBox(width: 400, child: Text('Its karaoke and its voice go from here. What you saved, and the song itself, stay.', style: body(14))),
                actions: [
                  TextButton(onPressed: () => Navigator.pop(context, false), child: const Text('Keep it')),
                  FilledButton(onPressed: () => Navigator.pop(context, true), child: const Text('Remove')),
                ],
              ));
      if (yes != true) return;
    }
    _p.letGo(j.dir.path);
    if (_p.of == j.song) _p.toggle(false);
    if (identical(_open, j)) _open = null;
    widget.splitter.remove(j);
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
  Widget build(BuildContext context) => CallbackShortcuts(
        bindings: {
          const SingleActivator(LogicalKeyboardKey.space): _p.toggle,
          const SingleActivator(LogicalKeyboardKey.arrowLeft): () => _p.seek(_p.at.value - 5),
          const SingleActivator(LogicalKeyboardKey.arrowRight): () => _p.seek(_p.at.value + 5),
          const SingleActivator(LogicalKeyboardKey.keyL): _p.repeat,
          for (final (k, h) in [(LogicalKeyboardKey.digit1, Hear.original), (LogicalKeyboardKey.digit2, Hear.karaoke), (LogicalKeyboardKey.digit3, Hear.singer)])
            SingleActivator(k): () {
              if (_p.apart) _p.listen(h);
            },
          SingleActivator(LogicalKeyboardKey.keyO, meta: Platform.isMacOS, control: !Platform.isMacOS): _choose,
        },
        child: Focus(
          autofocus: true,
          child: Scaffold(
            body: DropTarget(
              onDragEntered: (_) => setState(() => _over = true),
              onDragExited: (_) => setState(() => _over = false),
              onDragDone: (d) {
                setState(() => _over = false);
                _take([for (final f in d.files) f.path]);
              },
              child: Stack(children: [
                ListenableBuilder(
                  listenable: Listenable.merge([widget.splitter, _models, widget.door]),
                  builder: (context, _) => LayoutBuilder(builder: (context, box) {
                    final jobs = widget.splitter.jobs;
                    if (_open != null && !jobs.contains(_open)) _open = null; // a phone fetched it
                    if (jobs.isEmpty) return _first(box.maxWidth);
                    final wide = box.maxWidth >= 860, j = _open ?? (wide ? jobs.first : null);
                    if (!wide) return j == null ? _side() : _page(j, back: () => _show(null));
                    return Row(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                      SizedBox(width: 316, child: ColoredBox(color: C.surface, child: _side())),
                      Expanded(child: Align(alignment: Alignment.topCenter, child: ConstrainedBox(constraints: const BoxConstraints(maxWidth: 1100), child: _page(j!)))),
                    ]);
                  }),
                ),
                if (_over)
                  Positioned.fill(
                    child: IgnorePointer(
                      child: Container(
                        margin: const EdgeInsets.all(12),
                        decoration: BoxDecoration(color: C.bg.withValues(alpha: 0.88), borderRadius: BorderRadius.circular(20), border: Border.all(color: C.volt, width: 3)),
                        child: Center(child: Text('Drop it: ${_mode.title}', style: display(28))),
                      ),
                    ),
                  ),
              ]),
            ),
          ),
        ),
      );

  Widget _page(SplitJob j, {VoidCallback? back}) => SongPage(key: ObjectKey(j), job: j, player: _p, peaks: widget.peaks, onBack: back, onRemove: () => _remove(j), onAgain: () => widget.splitter.again(j));

  Widget _head() => Row(children: [
        ClipRRect(borderRadius: BorderRadius.circular(10), child: Image.asset('assets/icon/app_icon.png', width: 38, height: 38, excludeFromSemantics: true)),
        const SizedBox(width: 12),
        Expanded(child: Text('OWO Splitter', style: display(20))),
        IconButton(tooltip: 'Licences', onPressed: () => showLicensePage(context: context, applicationName: 'OWO Splitter'), icon: const Icon(Icons.info_outline_rounded, color: C.dim, size: 20)),
      ]);

  // ---- nothing here yet: one thing to do

  Widget _first(double w) => SingleChildScrollView(
        padding: const EdgeInsets.all(28),
        child: Center(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 680),
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              _head(),
              const SizedBox(height: 40),
              Text('Any song.\nWithout the singer.', style: display(w < 520 ? 34 : 46)),
              const SizedBox(height: 10),
              Text('Get the karaoke and the voice of a song, each by itself. Everything happens on this computer; nothing is uploaded.', style: body(16, color: C.dim)),
              const SizedBox(height: 28),
              _ready(big: true),
              const SizedBox(height: 14),
              _phone(),
            ]),
          ),
        ),
      );

  /// Which quality, what it needs, and the way in for songs.
  Widget _ready({bool big = false}) => Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        _modes(),
        const SizedBox(height: 8),
        Text(_mode.about, style: body(13, color: C.dim)),
        const SizedBox(height: 14),
        if (!_models.ready(_mode))
          _needs()
        else if (big)
          _hero()
        else
          SizedBox(width: double.infinity, child: OutlinedButton.icon(onPressed: _choose, icon: const Icon(Icons.add_rounded, size: 20), label: const Text('Add songs'))),
        if (_why != null) Padding(padding: const EdgeInsets.only(top: 10), child: Text(_why!, style: body(13, color: C.amber, w: 600))),
      ]);

  Widget _hero() => Semantics(
        button: true,
        child: InkWell(
          borderRadius: BorderRadius.circular(18),
          onTap: _choose,
          child: Ink(
            width: double.infinity,
            padding: const EdgeInsets.symmetric(vertical: 40, horizontal: 20),
            decoration: BoxDecoration(color: C.surface, borderRadius: BorderRadius.circular(18), border: Border.all(color: C.line)),
            child: Column(children: [
              Container(width: 64, height: 64, decoration: const BoxDecoration(color: C.volt, shape: BoxShape.circle), child: const Icon(Icons.add_rounded, size: 36, color: C.onVolt)),
              const SizedBox(height: 16),
              Text('Drop songs here, or click to choose', textAlign: TextAlign.center, style: body(17, w: 700)),
              const SizedBox(height: 4),
              Text('$_kinds, up to half an hour each', textAlign: TextAlign.center, style: body(13, color: C.dim)),
            ]),
          ),
        ),
      );

  Widget _modes() => Container(
        padding: const EdgeInsets.all(4),
        decoration: BoxDecoration(color: C.bg, borderRadius: BorderRadius.circular(14), border: Border.all(color: C.line)),
        child: Row(children: [
          for (final m in Mode.values)
            Expanded(
              child: Semantics(
                button: true,
                selected: _mode == m,
                child: Material(
                  color: _mode == m ? C.high : Colors.transparent,
                  borderRadius: BorderRadius.circular(10),
                  child: InkWell(
                    borderRadius: BorderRadius.circular(10),
                    onTap: () => setState(() {
                      _mode = m;
                      _why = null;
                    }),
                    child: Padding(padding: const EdgeInsets.symmetric(vertical: 11, horizontal: 6), child: Text(m.title, textAlign: TextAlign.center, style: body(14, w: 700, color: _mode == m ? C.text : C.dim))),
                  ),
                ),
              ),
            ),
        ]),
      );

  Widget _needs() {
    final need = [for (final m in _mode.models) if (!_models.has(m)) m];
    VoiceModel? now;
    for (final m in need) {
      if (_models.going(m) != null) now = m;
    }
    final why = [for (final m in need) ?_models.why[m.id]].firstOrNull, at = now == null ? 0.0 : _models.going(now)!;
    return Panel(
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Text(now == null ? 'One download first, ${sizeOf(need.fold(0, (s, m) => s + m.bytes))}' : (at >= 1 ? 'Checking ${now.name}' : 'Getting ${now.name}, ${(at * 100).floor()}%'), style: body(15, w: 700)),
        const SizedBox(height: 4),
        Text('The trained model that hears the singer. It stays on this computer.', style: body(13, color: C.dim)),
        const SizedBox(height: 12),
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

  // ---- the songs

  Widget _side() => Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        Expanded(
          child: ListView(padding: const EdgeInsets.fromLTRB(16, 18, 16, 16), children: [
            _head(),
            const SizedBox(height: 18),
            _ready(),
            const SizedBox(height: 22),
            Text('Songs', style: body(13, w: 700, color: C.dim)),
            const SizedBox(height: 6),
            for (final j in widget.splitter.jobs) _row(j),
          ]),
        ),
        const Divider(height: 1, color: C.line),
        _phoneLine(),
      ]);

  Widget _row(SplitJob j) => ListenableBuilder(
        listenable: Listenable.merge([j, _p]),
        builder: (context, _) {
          final on = identical(_open ?? widget.splitter.jobs.first, j), sounds = _p.playing && (_p.of == j.music || _p.of == j.song || _p.of == j.opened);
          final (icon, color, say) = switch (j.state) {
            JobState.done => (Icons.check_rounded, C.dim, [j.mode.title, if (j.quality != null) clock(j.quality!.seconds)].join('  ·  ')),
            JobState.waiting => (Icons.schedule_rounded, C.dim, 'Waiting'),
            JobState.working => (Icons.pause_rounded, C.volt, j.paused ? 'Paused, ${(j.at * 100).floor()}%' : '${(j.at * 100).floor()}%${j.left == null ? '' : ', ${leftOf(j.left!)}'}'),
            JobState.stopped => (Icons.stop_rounded, C.dim, 'Stopped'),
            JobState.failed => (Icons.error_outline_rounded, C.amber, 'It did not work'),
          };
          return Padding(
            padding: const EdgeInsets.only(bottom: 4),
            child: Semantics(
              button: true,
              selected: on,
              child: Material(
                color: on ? C.high : Colors.transparent,
                borderRadius: BorderRadius.circular(12),
                child: InkWell(
                  borderRadius: BorderRadius.circular(12),
                  onTap: () => _show(j),
                  child: Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
                    child: Row(children: [
                      SizedBox(
                        width: 26,
                        height: 26,
                        child: sounds
                            ? const Icon(Icons.graphic_eq_rounded, size: 22, color: C.volt, semanticLabel: 'Playing')
                            : j.state == JobState.working && !j.paused
                                ? Padding(padding: const EdgeInsets.all(3), child: CircularProgressIndicator(value: j.at < 0.01 ? null : j.at, strokeWidth: 3, backgroundColor: C.line))
                                : Icon(icon, size: 20, color: color),
                      ),
                      const SizedBox(width: 12),
                      Expanded(
                        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                          Text(j.title, maxLines: 1, overflow: TextOverflow.ellipsis, style: body(14, w: 600)),
                          Text(j.fromPhone ? '$say, for a phone' : say, maxLines: 1, overflow: TextOverflow.ellipsis, style: body(12, color: C.dim)),
                        ]),
                      ),
                    ]),
                  ),
                ),
              ),
            ),
          );
        },
      );

  // ---- the phone

  bool get _net => widget.door.port != null && _addresses.isNotEmpty;
  String get _code => '${widget.door.code.substring(0, 3)} ${widget.door.code.substring(3)}';

  Widget _phoneLine() => InkWell(
        onTap: () => showDialog<void>(
            context: context,
            builder: (context) => Dialog(child: SizedBox(width: 460, child: SingleChildScrollView(child: ListenableBuilder(listenable: widget.door, builder: (_, _) => _phone()))))),
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 12),
          child: Row(children: [
            Icon(Icons.phone_iphone_rounded, size: 22, color: widget.door.here.isEmpty ? C.dim : C.volt),
            const SizedBox(width: 12),
            Expanded(
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Text(widget.door.here.isNotEmpty ? 'Phone connected' : 'Connect your phone', style: body(14, w: 600)),
                if (_net) Text('Code  $_code', style: body(13, color: C.dim)),
              ]),
            ),
            const Icon(Icons.chevron_right_rounded, color: C.dim),
          ]),
        ),
      );

  Widget _phone() {
    final d = widget.door, port = d.port;
    return Panel(
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Row(children: [const Icon(Icons.phone_iphone_rounded, color: C.lilac), const SizedBox(width: 10), Expanded(child: Text('Use it from AP-OWO', style: display(18)))]),
        const SizedBox(height: 8),
        if (!_net)
          Text(port == null ? 'Phones cannot connect: this computer did not open its door. Restart the app.' : 'Join the same Wi-Fi as your phone. This computer is in no network now.', style: body(14, color: C.amber, w: 600))
        else ...[
          Text('On your phone, open Karaoke in AP-OWO, choose High quality and connect your computer. It asks for this code, once.', style: body(14, color: C.dim)),
          const SizedBox(height: 14),
          Semantics(label: d.code.split('').join(' '), excludeSemantics: true, child: SelectableText(_code, style: display(38, color: C.volt))),
          const SizedBox(height: 8),
          Text('If the phone does not find it, type the address:', style: body(12, color: C.dim)),
          for (final a in _addresses.take(3)) SelectableText(port == usualPort ? a : '$a:$port', style: body(15, w: 600)),
        ],
        if (d.phones.isNotEmpty) ...[
          const Divider(height: 30, color: C.line),
          for (final p in d.phones)
            Row(children: [
              Icon(Icons.circle, size: 10, color: d.here.contains(p.id) ? C.volt : C.faint),
              const SizedBox(width: 10),
              Expanded(child: Text(d.here.contains(p.id) ? '${p.name}, connected' : p.name, style: body(14), overflow: TextOverflow.ellipsis)),
              TextButton(onPressed: () => d.forget(p), child: const Text('Forget')),
            ]),
        ],
      ]),
    );
  }
}
