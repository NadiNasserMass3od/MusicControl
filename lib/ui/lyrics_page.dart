import 'package:audio_service/audio_service.dart';
import 'package:drift/drift.dart' show Value;
import 'package:flutter/material.dart';

import '../core/arabic_normalizer.dart';
import '../data/database.dart';
import '../data/lyrics_service.dart';
import '../data/queries.dart';
import '../main.dart';
import 'lyrics_edit_page.dart';

/// Lyrics of one song. Looks on the phone first (saved copy, .lrc next to the
/// file, tag inside the file). Goes online only when the user taps the button.
class LyricsPage extends StatefulWidget {
  const LyricsPage({super.key, required this.song});

  final Song song;

  @override
  State<LyricsPage> createState() => _LyricsPageState();
}

class _LyricsPageState extends State<LyricsPage> {
  final LyricsService _service = LyricsService();
  final ScrollController _scroll = ScrollController();

  bool _loading = true;
  bool _fetching = false;
  String? _message;
  String _plain = '';
  List<LrcLine> _lines = const [];
  String _source = '';
  int _lastLine = -1;

  static const double _lineHeight = 52;

  @override
  void initState() {
    super.initState();
    _load();
  }

  @override
  void dispose() {
    _scroll.dispose();
    super.dispose();
  }

  Future<void> _load() async {
    try {
      final saved = await db.getLyrics(widget.song.id);
      if (saved != null) {
        _apply(saved.plain, saved.synced, saved.source);
        return;
      }
      final local = await _service.loadLocal(widget.song);
      if (local != null) {
        await _save(local);
        _apply(local.plain, local.synced, local.source);
        return;
      }
    } catch (e) {
      _message = 'تعذر قراءة الكلمات: $e';
    }
    if (mounted) setState(() => _loading = false);
  }

  void _apply(String plain, String? synced, String source) {
    if (!mounted) return;
    setState(() {
      _plain = plain;
      _lines = synced == null ? const [] : parseLrc(synced);
      _source = source;
      _loading = false;
    });
  }

  Future<void> _save(LyricsResult r) {
    return db.saveLyrics(
      LyricsCompanion(
        songId: Value(widget.song.id),
        plain: Value(r.plain),
        synced: Value(r.synced),
        source: Value(r.source),
        fetchedAtMs: Value(DateTime.now().millisecondsSinceEpoch),
        textN: Value(normalizeArabic(r.plain)),
      ),
    );
  }

  Future<void> _edit() async {
    final saved = await Navigator.of(context).push<bool>(
      MaterialPageRoute<bool>(builder: (_) => LyricsEditPage(song: widget.song)),
    );
    if (saved == true) {
      setState(() => _loading = true);
      await _load();
    }
  }

  Future<void> _fetch() async {
    if (_plain.isNotEmpty || _lines.isNotEmpty) {
      final ok = await showDialog<bool>(
        context: context,
        builder: (c) => AlertDialog(
          title: const Text('استبدال الكلمات؟'),
          content: const Text('الكلمات الحالية هتتبدل بالنسخة اللي هتتجاب من الإنترنت.'),
          actions: [
            TextButton(onPressed: () => Navigator.pop(c, false), child: const Text('لا')),
            FilledButton(onPressed: () => Navigator.pop(c, true), child: const Text('استبدل')),
          ],
        ),
      );
      if (ok != true) return;
    }
    setState(() {
      _fetching = true;
      _message = null;
    });
    try {
      final r = await _service.fetchOnline(widget.song);
      if (r == null) {
        if (mounted) setState(() => _message = 'مالقيتش كلمات للأغنية دي');
      } else {
        await _save(r);
        _apply(r.plain, r.synced, r.source);
      }
    } on LyricsException catch (e) {
      if (mounted) setState(() => _message = e.message);
    } catch (e) {
      if (mounted) setState(() => _message = 'حصل خطأ: $e');
    } finally {
      if (mounted) setState(() => _fetching = false);
    }
  }

  String get _sourceLabel => switch (_source) {
        'lrc' => 'من ملف .lrc جنب الأغنية',
        'tag' => 'من داخل ملف الأغنية',
        'lrclib' => 'من LRCLIB (اتحفظت على موبايلك)',
        'manual' => 'كتبتها بنفسك',
        _ => '',
      };

  @override
  Widget build(BuildContext context) {
    final hasText = _plain.isNotEmpty || _lines.isNotEmpty;
    return Scaffold(
      appBar: AppBar(
        title: Text(widget.song.title, maxLines: 1, overflow: TextOverflow.ellipsis),
      ),
      bottomNavigationBar: SafeArea(
        child: Padding(
          padding: const EdgeInsets.fromLTRB(16, 8, 16, 12),
          child: Row(
            children: [
              Expanded(
                child: FilledButton.icon(
                  onPressed: _fetching ? null : _fetch,
                  icon: const Icon(Icons.cloud_download_rounded),
                  label: Text(_fetching ? 'بجيب...' : 'جلب من الإنترنت'),
                ),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: FilledButton.tonalIcon(
                  onPressed: _edit,
                  icon: const Icon(Icons.edit_rounded),
                  label: Text(hasText ? 'تعديل' : 'كتابة بنفسي'),
                ),
              ),
            ],
          ),
        ),
      ),
      body: _loading
          ? const Center(child: CircularProgressIndicator())
          : hasText
              ? _content()
              : _empty(),
    );
  }

  Widget _empty() {
    return Center(
      child: Padding(
        padding: const EdgeInsets.all(24),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            const Icon(Icons.lyrics_rounded, size: 64),
            const SizedBox(height: 12),
            const Text(
              'مفيش كلمات محفوظة للأغنية دي. اضغط "جلب من الإنترنت" تحت، '
              'أو اكتبها بنفسك. هتتحفظ على موبايلك وتشتغل من غير نت.',
              textAlign: TextAlign.center,
            ),
            if (_message != null) ...[
              const SizedBox(height: 12),
              Text(_message!, textAlign: TextAlign.center),
            ],
          ],
        ),
      ),
    );
  }

  Widget _content() {
    return Column(
      children: [
        if (_message != null) Padding(padding: const EdgeInsets.all(8), child: Text(_message!)),
        if (_fetching) const LinearProgressIndicator(),
        Expanded(child: _lines.isNotEmpty ? _synced() : _plainView()),
        Padding(
          padding: const EdgeInsets.all(8),
          child: Text(_sourceLabel, style: Theme.of(context).textTheme.bodySmall),
        ),
      ],
    );
  }

  Widget _plainView() {
    return SingleChildScrollView(
      padding: const EdgeInsets.all(20),
      child: SelectableText(
        _plain,
        textAlign: TextAlign.center,
        style: const TextStyle(fontSize: 18, height: 1.9),
      ),
    );
  }

  /// Lines with time stamps. When this song is the one playing, the current
  /// line is highlighted and scrolled into view; tapping a line seeks to it.
  Widget _synced() {
    return StreamBuilder<MediaItem?>(
      stream: audioReady.value ? audioHandler.mediaItem : const Stream.empty(),
      builder: (context, itemSnap) {
        final playingThis = itemSnap.data?.id == widget.song.id.toString();
        return StreamBuilder<Duration>(
          stream: playingThis ? AudioService.position : const Stream.empty(),
          builder: (context, posSnap) {
            var current = -1;
            if (playingThis && posSnap.hasData) {
              final pos = posSnap.data!;
              for (var i = 0; i < _lines.length; i++) {
                if (_lines[i].time <= pos) {
                  current = i;
                } else {
                  break;
                }
              }
              if (current != _lastLine && current >= 0) {
                _lastLine = current;
                WidgetsBinding.instance.addPostFrameCallback((_) {
                  if (!_scroll.hasClients) return;
                  final target = current * _lineHeight -
                      _scroll.position.viewportDimension / 2 +
                      _lineHeight / 2;
                  _scroll.animateTo(
                    target.clamp(0.0, _scroll.position.maxScrollExtent),
                    duration: const Duration(milliseconds: 300),
                    curve: Curves.easeOut,
                  );
                });
              }
            }
            return ListView.builder(
              controller: _scroll,
              itemCount: _lines.length,
              itemExtent: _lineHeight,
              itemBuilder: (context, i) {
                final active = i == current;
                return InkWell(
                  onTap: playingThis ? () => audioHandler.seek(_lines[i].time) : null,
                  child: Center(
                    child: Text(
                      _lines[i].text,
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      textAlign: TextAlign.center,
                      style: TextStyle(
                        fontSize: active ? 22 : 17,
                        fontWeight: active ? FontWeight.bold : FontWeight.normal,
                        color: active
                            ? Theme.of(context).colorScheme.primary
                            : Theme.of(context).colorScheme.onSurface.withValues(alpha: 0.65),
                      ),
                    ),
                  ),
                );
              },
            );
          },
        );
      },
    );
  }
}
