// One song, large: listen, compare, mix and save. While the models work, the song itself can already be heard.
import 'dart:io';

import 'package:file_selector/file_selector.dart';
import 'package:material_ui/material_ui.dart';
import 'package:url_launcher/url_launcher.dart';

import '../core/player.dart';
import '../core/splitter.dart';
import 'look.dart';
import 'waves.dart';

class SongPage extends StatefulWidget {
  const SongPage({super.key, required this.job, required this.player, required this.onRemove, required this.onAgain, this.onBack, this.peaks});
  final SplitJob job;
  final Player player;
  final VoidCallback onRemove, onAgain;

  /// On a narrow window: to the list.
  final VoidCallback? onBack;

  /// Tests: pictures instead of files.
  final Peaks? peaks;
  @override
  State<SongPage> createState() => _SongPageState();
}

class _SongPageState extends State<SongPage> {
  Peaks? _song, _music, _voice;
  bool _asked = false, _halves = false, _saving = false, _more = false;
  SplitJob get j => widget.job;
  Player get p => widget.player;
  bool get _done => j.state == JobState.done;
  String get _file => File(j.opened).existsSync() ? j.opened : j.song;

  @override
  void initState() {
    super.initState();
    _song = _music = _voice = widget.peaks;
    j.addListener(_look);
    WidgetsBinding.instance.addPostFrameCallback((_) => _look());
  }

  @override
  void dispose() {
    j.removeListener(_look);
    super.dispose();
  }

  /// Puts what there is into the player: first the song, later its halves, at the same place in the song.
  Future<void> _look() async {
    if (!mounted || widget.peaks != null) return;
    if (_done && !_halves) {
      _halves = true;
      final seconds = j.quality?.seconds ?? 0, was = p.of == _file || p.of == j.song;
      p.open(j.music, voiceFile: j.voice, seconds: seconds, stay: was);
      if (was) p.listen(Hear.karaoke); // what it was made for
      final a = await p.peaks(j.music), b = await p.peaks(j.voice);
      if (mounted) {
        setState(() {
          _music = a;
          _voice = b;
        });
      }
    } else if (!_done && !_asked && File(_file).existsSync()) {
      if (applesOwn.contains(j.song.split('.').last.toLowerCase()) && !File(j.opened).existsSync()) return; // not opened yet
      _asked = true;
      _halves = false;
      final a = await p.peaks(_file);
      if (!mounted || a == null || _done) return;
      setState(() => _song = a);
      p.open(_file, seconds: a.seconds);
    }
  }

  @override
  void didUpdateWidget(SongPage old) {
    super.didUpdateWidget(old);
    if (j.state == JobState.waiting) _halves = _asked = false;
  }

  Future<void> _save(double music, double voice, String what) async {
    final to = await getSaveLocation(suggestedName: '${j.title} ($what).wav'.replaceAll(RegExp(r'[/\\:]'), '-'), acceptedTypeGroups: [const XTypeGroup(label: 'WAV', extensions: ['wav'])]);
    if (to == null || !mounted) return;
    setState(() => _saving = true);
    final path = to.path.toLowerCase().endsWith('.wav') ? to.path : '${to.path}.wav', why = await p.save(j.music, music, j.voice, voice, path);
    if (!mounted) return;
    setState(() => _saving = false);
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(
      content: Text(why ?? 'Saved: ${path.split(Platform.pathSeparator).last}'),
      action: why == null ? SnackBarAction(label: 'Show', textColor: C.volt, onPressed: () => showInFolder(path)) : null,
    ));
  }

  @override
  Widget build(BuildContext context) => ListenableBuilder(
        listenable: Listenable.merge([j, p]),
        builder: (context, _) => SingleChildScrollView(
          padding: const EdgeInsets.fromLTRB(32, 24, 32, 32),
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            _title(),
            const SizedBox(height: 24),
            if (_done) ...[_lanes(), const SizedBox(height: 20), _transport(), const SizedBox(height: 28), _keep(), if ((j.quality?.agree.length ?? 0) > 1) _sure()] else ..._before(),
          ]),
        ),
      );

  Widget _title() {
    final q = j.quality;
    return Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
      if (widget.onBack != null) Padding(padding: const EdgeInsets.only(right: 6), child: IconButton(tooltip: 'All songs', onPressed: widget.onBack, icon: const Icon(Icons.arrow_back_rounded))),
      Expanded(
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Text(j.title, maxLines: 2, overflow: TextOverflow.ellipsis, style: display(28)),
          const SizedBox(height: 4),
          Text([j.fromPhone ? '${j.mode.title}, for a phone' : j.mode.title, if (q != null && q.seconds > 0) clock(q.seconds), if (q != null && q.took > 0) 'made in ${timeOf(q.took)}'].join('  ·  '), style: body(14, color: C.dim)),
        ]),
      ),
      if (!j.fromPhone)
        PopupMenuButton<int>(
          tooltip: 'More',
          icon: const Icon(Icons.more_horiz_rounded),
          onSelected: (v) => v == 0 ? showInFolder(j.voice) : widget.onRemove(),
          itemBuilder: (_) => [
            if (_done) const PopupMenuItem(value: 0, child: Text('Show its files')),
            const PopupMenuItem(value: 1, child: Text('Remove from OWO Splitter')),
          ],
        ),
    ]);
  }

  // ---- before it is done

  List<Widget> _before() {
    final bad = j.state == JobState.failed || j.state == JobState.stopped, left = j.left;
    return [
      Panel(
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Waves(player: p, peaks: _song, color: C.volt, heard: bad ? null : j.at, height: 120, live: p.of == _file, label: 'The song'),
          const SizedBox(height: 16),
          Semantics(
            liveRegion: true,
            child: Text(
                bad
                    ? (j.state == JobState.stopped ? 'Stopped.' : j.error ?? 'It did not work.')
                    : j.state == JobState.waiting
                        ? 'Waiting for the song before it'
                        : j.paused
                            ? 'Paused at ${(j.at * 100).floor()}%'
                            : '${j.stage}, ${(j.at * 100).floor()}%${left == null ? '' : ', ${leftOf(left)}'}',
                style: body(16, w: 700, color: bad ? C.amber : C.text)),
          ),
          if (!bad) ...[
            const SizedBox(height: 4),
            Text(j.on == 'CPU' ? 'No graphics chip was found that can help, so this is slow.' : 'You can listen to the song meanwhile, or do something else.', style: body(13, color: C.dim)),
          ],
          const SizedBox(height: 16),
          Wrap(spacing: 10, runSpacing: 10, children: [
            if (bad && !j.fromPhone) FilledButton.icon(onPressed: widget.onAgain, icon: const Icon(Icons.refresh_rounded, size: 18), label: const Text('Try again')),
            if (bad) OutlinedButton(onPressed: widget.onRemove, child: const Text('Remove')),
            if (j.state == JobState.working && SplitJob.canPause)
              OutlinedButton.icon(onPressed: j.pause, icon: Icon(j.paused ? Icons.play_arrow_rounded : Icons.pause_rounded, size: 18), label: Text(j.paused ? 'Go on' : 'Pause the work')),
            if (!bad) TextButton(onPressed: j.stop, child: const Text('Stop')),
          ]),
        ]),
      ),
      if (_song != null) ...[const SizedBox(height: 20), _transport()],
    ];
  }

  // ---- done: two lanes, one line through both

  Widget _lanes() => Panel(
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          if (j.quality != null && j.quality!.sung < 0.01) Padding(padding: const EdgeInsets.only(bottom: 14), child: Text(j.quality!.verdict, style: body(14, color: C.amber, w: 600))),
          _lane('Music', Icons.music_note_rounded, C.lilac, _music, p.music, (v) => p.set(music: v)),
          const SizedBox(height: 14),
          _lane('Voice', Icons.mic_rounded, C.volt, _voice, p.voice, (v) => p.set(voice: v)),
        ]),
      );

  Widget _lane(String name, IconData icon, Color color, Peaks? peaks, double v, void Function(double) set) {
    final knob = Row(mainAxisSize: MainAxisSize.min, children: [
      IconButton(
          tooltip: v > 0 ? 'Mute the ${name.toLowerCase()}' : 'Bring the ${name.toLowerCase()} back',
          onPressed: () => set(v > 0 ? 0 : 1),
          icon: Icon(v > 0 ? icon : (name == 'Voice' ? Icons.mic_off_rounded : Icons.music_off_rounded), color: v > 0 ? color : C.faint)),
      Expanded(
        child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.start, children: [
          Padding(padding: const EdgeInsets.only(left: 6), child: Text(name, style: body(14, w: 700))),
          SizedBox(
              height: 32,
              child: SliderTheme(data: SliderTheme.of(context).copyWith(activeTrackColor: color, overlayShape: const RoundSliderOverlayShape(overlayRadius: 14)), child: Slider(value: v, onChanged: set, semanticFormatterCallback: (x) => '$name ${(x * 100).round()} percent', padding: const EdgeInsets.symmetric(horizontal: 8)))),
        ]),
      ),
    ]);
    final wave = Waves(player: p, peaks: peaks, color: color, gain: v, live: p.of == j.music, label: '$name, place in the song');
    return LayoutBuilder(
        builder: (context, box) => box.maxWidth < 560
            ? Column(children: [SizedBox(width: double.infinity, child: knob), wave])
            : Row(children: [SizedBox(width: 178, child: knob), const SizedBox(width: 14), Expanded(child: wave)]));
  }

  Widget _transport() {
    final apart = _done, loop = p.loop != null, from = p.loopFrom != null;
    final buttons = Row(mainAxisSize: MainAxisSize.min, children: [
      IconButton(tooltip: 'Back 10 seconds', onPressed: () => p.seek(p.at.value - 10), icon: const Icon(Icons.replay_10_rounded, size: 28)),
      const SizedBox(width: 8),
      Tooltip(
        message: '${p.playing ? 'Pause' : 'Play'} (space)',
        child: Material(
          color: C.volt,
          shape: const CircleBorder(),
          child: InkWell(
            customBorder: const CircleBorder(),
            onTap: p.toggle,
            child: SizedBox(width: 64, height: 64, child: Icon(p.playing ? Icons.pause_rounded : Icons.play_arrow_rounded, size: 38, color: C.onVolt, semanticLabel: p.playing ? 'Pause' : 'Play')),
          ),
        ),
      ),
      const SizedBox(width: 8),
      IconButton(tooltip: 'On 10 seconds', onPressed: () => p.seek(p.at.value + 10), icon: const Icon(Icons.forward_10_rounded, size: 28)),
    ]);
    final time = ValueListenableBuilder(
        valueListenable: p.at, builder: (_, at, _) => Text('${clock(at)}  /  ${clock(p.length)}', style: body(15, w: 600).copyWith(fontFeatures: const [FontFeature.tabularFigures()])));
    final round = Tooltip(
      message: loop ? 'Play on through the song (L)' : (from ? 'Press again where the part ends (L)' : 'Repeat a part: press where it begins (L)'),
      child: OutlinedButton.icon(
          style: loop || from ? OutlinedButton.styleFrom(foregroundColor: C.lilac, side: const BorderSide(color: C.lilac)) : null,
          onPressed: p.repeat,
          icon: const Icon(Icons.repeat_rounded, size: 18),
          label: Text(loop ? 'Repeating' : (from ? 'Now the end' : 'Repeat a part'))),
    );
    final loud = SizedBox(
      width: 150,
      child: Row(children: [
        const Icon(Icons.volume_up_rounded, size: 20, color: C.dim),
        Expanded(child: Slider(value: p.loud, onChanged: (v) => p.set(loud: v), semanticFormatterCallback: (x) => 'Volume ${(x * 100).round()} percent')),
      ]),
    );
    return SizedBox(width: double.infinity, child: Column(children: [
      if (apart) ...[
        Wrap(alignment: WrapAlignment.center, spacing: 8, runSpacing: 8, children: [for (final h in Hear.values) _hear(h)]),
        const SizedBox(height: 18),
      ],
      Wrap(alignment: WrapAlignment.center, crossAxisAlignment: WrapCrossAlignment.center, spacing: 26, runSpacing: 14, children: [time, buttons, round, loud]),
      if (p.why != null) Padding(padding: const EdgeInsets.only(top: 12), child: Text(p.why!, style: body(14, color: C.amber, w: 600))),
    ]));
  }

  Widget _hear(Hear h) {
    final on = p.hear == h;
    return Semantics(
      button: true,
      selected: on,
      child: Tooltip(
        message: 'Key ${h.index + 1}',
        excludeFromSemantics: true,
        child: Material(
          color: on ? C.text : C.raised,
          shape: StadiumBorder(side: BorderSide(color: on ? C.text : C.line)),
          child: InkWell(
              customBorder: const StadiumBorder(),
              onTap: () => p.listen(h),
              child: Padding(padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 12), child: Text(h.title, style: body(14, w: 700, color: on ? C.bg : C.text)))),
        ),
      ),
    );
  }

  Widget _keep() {
    final own = p.hear == null;
    return Panel(
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Text('Save', style: display(18)),
        const SizedBox(height: 2),
        Text('WAV, 24 bit. Opens in every music program.', style: body(13, color: C.dim)),
        const SizedBox(height: 14),
        Wrap(spacing: 10, runSpacing: 10, children: [
          OutlinedButton.icon(onPressed: _saving ? null : () => _save(1, 0, 'karaoke'), icon: const Icon(Icons.music_note_rounded, size: 18), label: const Text('Karaoke')),
          OutlinedButton.icon(onPressed: _saving ? null : () => _save(0, 1, 'voice'), icon: const Icon(Icons.mic_rounded, size: 18), label: const Text('Voice')),
          if (own) OutlinedButton.icon(onPressed: _saving ? null : () => _save(p.music, p.voice, 'my mix'), icon: const Icon(Icons.tune_rounded, size: 18), label: const Text('My mix, as I hear it')),
          if (_saving) const Padding(padding: EdgeInsets.all(12), child: SizedBox(width: 20, height: 20, child: CircularProgressIndicator(strokeWidth: 2.5))),
        ]),
      ]),
    );
  }

  Widget _sure() {
    final q = j.quality!;
    if (q.sung < 0.01) return const SizedBox();
    return Padding(
      padding: const EdgeInsets.only(top: 14),
      child: Panel(
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Text(q.verdict, style: body(14, w: 600)),
          TextButton(onPressed: () => setState(() => _more = !_more), child: Text(_more ? 'Hide the details' : 'How each model did')),
          if (_more) ...[
            for (final a in q.agree.entries)
              Padding(
                padding: const EdgeInsets.only(top: 8),
                child: Semantics(
                  label: '${a.key}: ${a.value.toStringAsFixed(1)} decibels from the result',
                  excludeSemantics: true,
                  child: Row(children: [
                    Expanded(child: Text(a.key, style: body(13, color: C.dim), overflow: TextOverflow.ellipsis)),
                    const SizedBox(width: 10),
                    Expanded(child: LinearProgressIndicator(value: (a.value / 30).clamp(0.02, 1), minHeight: 6, borderRadius: BorderRadius.circular(3), backgroundColor: C.high, color: C.lilac)),
                    const SizedBox(width: 10),
                    SizedBox(width: MediaQuery.textScalerOf(context).scale(60), child: Text('${a.value.toStringAsFixed(1)} dB', textAlign: TextAlign.right, style: body(12, color: C.dim))),
                  ]),
                ),
              ),
            const SizedBox(height: 8),
            Text('How near each model was to the blend. It does not say how good it sounds.', style: body(12, color: C.dim)),
          ],
        ]),
      ),
    );
  }
}

/// The folder of [path], with the file chosen where the system can do that.
Future<void> showInFolder(String path) async {
  try {
    if (Platform.isMacOS) {
      await Process.run('/usr/bin/open', ['-R', path]);
    } else if (Platform.isWindows) {
      await Process.run('explorer.exe', ['/select,$path']);
    } else {
      await launchUrl(Uri.file(File(path).parent.path));
    }
  } catch (e) {
    debugPrint('folder: $e');
  }
}
