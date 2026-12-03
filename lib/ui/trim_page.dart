import 'dart:async';

import 'package:flutter/material.dart';
import 'package:just_audio/just_audio.dart';

import '../core/audio_tools.dart';
import '../core/i18n.dart';
import '../data/database.dart';
import '../main.dart';
import 'song_tile.dart' show formatDuration, showMessage;

/// Cuts a part of a song on the phone and saves it as a ringtone, alarm or
/// notification sound. Drag the two handles over the waveform.
class TrimPage extends StatefulWidget {
  const TrimPage({super.key, required this.song});

  final Song song;

  @override
  State<TrimPage> createState() => _TrimPageState();
}

class _TrimPageState extends State<TrimPage> {
  final AudioPlayer _player = AudioPlayer();
  late final TextEditingController _name =
      TextEditingController(text: '${widget.song.title} (${tr('قص')})');
  StreamSubscription<Duration>? _posSub;
  List<double>? _wave;
  String? _error;
  late int _totalMs = widget.song.durationMs;
  int _startMs = 0;
  int _endMs = 0;
  int _posMs = 0;
  bool _previewing = false;
  bool _busy = false;
  String _kind = 'ringtone';
  int _drag = 0; // 1 start, 2 end

  @override
  void initState() {
    super.initState();
    _endMs = _totalMs > 30000 ? 30000 : _totalMs;
    _load();
  }

  Future<void> _load() async {
    try {
      unawaited(audioHandler.pause());
      final w = await AudioTools.waveform(widget.song.path);
      await _player.setFilePath(widget.song.path);
      final d = _player.duration;
      if (d != null && d.inMilliseconds > 0) _totalMs = d.inMilliseconds;
      if (_endMs == 0 || _endMs > _totalMs) _endMs = _totalMs > 30000 ? 30000 : _totalMs;
      _posSub = _player.positionStream.listen((p) {
        if (!mounted) return;
        final ms = p.inMilliseconds;
        if (_previewing && ms >= _endMs) {
          _player.pause();
          _player.seek(Duration(milliseconds: _startMs));
          setState(() {
            _previewing = false;
            _posMs = _startMs;
          });
        } else {
          setState(() => _posMs = ms);
        }
      });
      if (mounted) setState(() => _wave = w);
    } catch (e) {
      if (mounted) setState(() => _error = tr('تعذر قراءة الملف: $e'));
    }
  }

  @override
  void dispose() {
    _posSub?.cancel();
    _player.dispose();
    _name.dispose();
    super.dispose();
  }

  Future<void> _togglePreview() async {
    if (_previewing) {
      await _player.pause();
      setState(() => _previewing = false);
      return;
    }
    await _player.seek(Duration(milliseconds: _startMs));
    setState(() => _previewing = true);
    unawaited(_player.play());
  }

  void _dragTo(double dx, double width) {
    if (_totalMs <= 0) return;
    final ms = (dx / width * _totalMs).round().clamp(0, _totalMs);
    setState(() {
      if (_drag == 1) {
        _startMs = ms.clamp(0, _endMs - 1000 < 0 ? 0 : _endMs - 1000);
      } else if (_drag == 2) {
        _endMs = ms.clamp((_startMs + 1000) > _totalMs ? _totalMs : _startMs + 1000, _totalMs);
      }
    });
  }

  void _nudge(bool start, int deltaMs) {
    setState(() {
      if (start) {
        _startMs = (_startMs + deltaMs).clamp(0, _endMs - 500 < 0 ? 0 : _endMs - 500);
      } else {
        _endMs = (_endMs + deltaMs).clamp(_startMs + 500 > _totalMs ? _totalMs : _startMs + 500, _totalMs);
      }
    });
  }

  Future<void> _save({required bool apply}) async {
    if (_busy) return;
    if (_endMs - _startMs < 500) {
      showMessage(context, tr('المقطع قصير جداً'));
      return;
    }
    setState(() => _busy = true);
    try {
      await _player.pause();
      _previewing = false;
      final uri = await AudioTools.trim(
        path: widget.song.path,
        startMs: _startMs,
        endMs: _endMs,
        name: _name.text.trim(),
        kind: _kind,
      );
      if (!mounted) return;
      if (!apply) {
        showMessage(context, tr('اتحفظ المقطع في مجلد الأصوات بتاع الموبايل'));
      } else if (await AudioTools.canWrite()) {
        await AudioTools.setDefault(uri, _kind);
        if (mounted) showMessage(context, tr('اتحفظ واتضبط كصوت للموبايل'));
      } else {
        showMessage(
          context,
          tr('اتحفظ المقطع. فعّل "تعديل إعدادات النظام" للتطبيق وارجع اضغط "حفظ وتعيين" تاني'),
        );
        await AudioTools.openWriteSettings();
      }
    } catch (e) {
      if (mounted) showMessage(context, tr('تعذر القص: $e'));
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Widget _time(String label, int ms, bool start) {
    return Expanded(
      child: Column(
        children: [
          Text(label, style: Theme.of(context).textTheme.bodySmall),
          Text(
            _fine(ms),
            style: const TextStyle(fontSize: 18, fontWeight: FontWeight.w800),
          ),
          Row(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              IconButton(
                visualDensity: VisualDensity.compact,
                icon: const Icon(Icons.remove_circle_outline),
                onPressed: () => _nudge(start, -500),
              ),
              IconButton(
                visualDensity: VisualDensity.compact,
                icon: const Icon(Icons.add_circle_outline),
                onPressed: () => _nudge(start, 500),
              ),
            ],
          ),
        ],
      ),
    );
  }

  String _fine(int ms) => '${formatDuration(ms)}.${((ms % 1000) ~/ 100)}';

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Scaffold(
      appBar: AppBar(title: Text(tr('قص ونغمة'))),
      body: _error != null
          ? Center(child: Padding(padding: const EdgeInsets.all(24), child: Text(_error!)))
          : _wave == null
              ? Center(
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      const CircularProgressIndicator(),
                      const SizedBox(height: 12),
                      Text(tr('بحلل الصوت...')),
                    ],
                  ),
                )
              : ListView(
                  padding: const EdgeInsets.fromLTRB(20, 8, 20, 32),
                  children: [
                    Text(
                      widget.song.title,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(fontSize: 18, fontWeight: FontWeight.w800),
                    ),
                    const SizedBox(height: 12),
                    Directionality(
                      textDirection: TextDirection.ltr,
                      child: LayoutBuilder(
                        builder: (context, box) {
                          final w = box.maxWidth;
                          return GestureDetector(
                            behavior: HitTestBehavior.opaque,
                            onHorizontalDragStart: (d) {
                              final x = d.localPosition.dx;
                              final sx = _startMs / _totalMs * w;
                              final ex = _endMs / _totalMs * w;
                              _drag = (x - sx).abs() <= (x - ex).abs() ? 1 : 2;
                              _dragTo(x, w);
                            },
                            onHorizontalDragUpdate: (d) => _dragTo(d.localPosition.dx, w),
                            onHorizontalDragEnd: (_) => _drag = 0,
                            child: SizedBox(
                              height: 140,
                              width: w,
                              child: CustomPaint(
                                painter: _WavePainter(
                                  peaks: _wave!,
                                  start: _startMs / _totalMs,
                                  end: _endMs / _totalMs,
                                  pos: _previewing ? _posMs / _totalMs : null,
                                  on: scheme.primary,
                                  off: scheme.onSurfaceVariant.withValues(alpha: 0.35),
                                  handle: scheme.primary,
                                ),
                              ),
                            ),
                          );
                        },
                      ),
                    ),
                    const SizedBox(height: 8),
                    Row(
                      children: [
                        _time(tr('البداية'), _startMs, true),
                        _time(tr('النهاية'), _endMs, false),
                      ],
                    ),
                    Center(
                      child: Text(
                        tr('المدة: ${_fine(_endMs - _startMs)}'),
                        style: Theme.of(context).textTheme.bodyMedium,
                      ),
                    ),
                    const SizedBox(height: 8),
                    Center(
                      child: FilledButton.tonalIcon(
                        onPressed: _togglePreview,
                        icon: Icon(_previewing ? Icons.pause_rounded : Icons.play_arrow_rounded),
                        label: Text(_previewing ? tr('إيقاف') : tr('سماع المقطع')),
                      ),
                    ),
                    const SizedBox(height: 16),
                    Wrap(
                      spacing: 8,
                      children: [
                        for (final e in {
                          'ringtone': tr('نغمة رنين'),
                          'alarm': tr('منبه'),
                          'notification': tr('إشعار'),
                        }.entries)
                          ChoiceChip(
                            label: Text(e.value),
                            selected: _kind == e.key,
                            onSelected: (_) => setState(() => _kind = e.key),
                          ),
                      ],
                    ),
                    const SizedBox(height: 12),
                    TextField(
                      controller: _name,
                      decoration: InputDecoration(labelText: tr('اسم المقطع')),
                    ),
                    const SizedBox(height: 16),
                    Row(
                      children: [
                        Expanded(
                          child: OutlinedButton(
                            onPressed: _busy ? null : () => _save(apply: false),
                            child: Text(tr('حفظ')),
                          ),
                        ),
                        const SizedBox(width: 12),
                        Expanded(
                          child: FilledButton(
                            onPressed: _busy ? null : () => _save(apply: true),
                            child: _busy
                                ? const SizedBox(
                                    height: 18,
                                    width: 18,
                                    child: CircularProgressIndicator(strokeWidth: 2),
                                  )
                                : Text(tr('حفظ وتعيين')),
                          ),
                        ),
                      ],
                    ),
                  ],
                ),
    );
  }
}

class _WavePainter extends CustomPainter {
  _WavePainter({
    required this.peaks,
    required this.start,
    required this.end,
    required this.pos,
    required this.on,
    required this.off,
    required this.handle,
  });

  final List<double> peaks;
  final double start;
  final double end;
  final double? pos;
  final Color on;
  final Color off;
  final Color handle;

  @override
  void paint(Canvas canvas, Size size) {
    final n = peaks.length;
    if (n == 0) return;
    final bw = size.width / n;
    final mid = size.height / 2;
    for (var i = 0; i < n; i++) {
      final x = i * bw + bw / 2;
      final f = (i + 0.5) / n;
      final h = (peaks[i] * (size.height - 24)).clamp(3.0, size.height);
      final p = Paint()
        ..color = (f >= start && f <= end) ? on : off
        ..strokeWidth = bw * 0.6
        ..strokeCap = StrokeCap.round;
      canvas.drawLine(Offset(x, mid - h / 2), Offset(x, mid + h / 2), p);
    }
    final hp = Paint()
      ..color = handle
      ..strokeWidth = 3;
    for (final f in [start, end]) {
      final x = f * size.width;
      canvas.drawLine(Offset(x, 0), Offset(x, size.height), hp);
      canvas.drawCircle(Offset(x, size.height / 2), 9, Paint()..color = handle);
    }
    if (pos != null) {
      canvas.drawLine(
        Offset(pos! * size.width, 0),
        Offset(pos! * size.width, size.height),
        Paint()
          ..color = Colors.white70
          ..strokeWidth = 2,
      );
    }
  }

  @override
  bool shouldRepaint(_WavePainter old) =>
      old.start != start || old.end != end || old.pos != pos || old.peaks != peaks;
}
