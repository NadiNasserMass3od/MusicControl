import 'package:drift/drift.dart' show Value;
import '../core/i18n.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../core/arabic_normalizer.dart';
import '../data/database.dart';
import '../data/lyrics_file_writer.dart';
import '../data/lyrics_service.dart';
import '../data/queries.dart';
import '../main.dart';
import 'lyrics_page.dart';

/// Form that asks LRCLIB and the Arabic web sources with what the user types. Pre-filled from the file
/// tags, every field can be corrected. Tapping an answer saves it.
/// Pops with true when saved.
class LyricsFetchPage extends StatefulWidget {
  const LyricsFetchPage({super.key, required this.song});

  final Song song;

  @override
  State<LyricsFetchPage> createState() => _LyricsFetchPageState();
}

class _LyricsFetchPageState extends State<LyricsFetchPage> {
  final _form = GlobalKey<FormState>();
  late final TextEditingController _title =
      TextEditingController(text: widget.song.title);
  late final TextEditingController _artist =
      TextEditingController(text: widget.song.artist);
  late final TextEditingController _year = TextEditingController();
  late final TextEditingController _album =
      TextEditingController(text: widget.song.album);
  final LyricsService _service = LyricsService();

  bool _searching = false;
  bool _saved = false;
  String? _message;
  List<LyricsCandidate>? _results;

  @override
  void dispose() {
    _title.dispose();
    _artist.dispose();
    _year.dispose();
    _album.dispose();
    super.dispose();
  }

  Future<void> _search({bool refresh = false}) async {
    if (!(_form.currentState?.validate() ?? false)) return;
    FocusScope.of(context).unfocus();
    setState(() {
      _searching = true;
      _message = null;
      _results = null;
    });
    try {
      final r = await _service.searchOnline(
        title: _title.text.trim(),
        artist: _artist.text.trim(),
        album: _album.text.trim(),
        refresh: refresh,
        durationSec: (widget.song.durationMs / 1000).round(),
      );
      if (!mounted) return;
      setState(() {
        _results = r;
        if (r.isEmpty) {
          _message = tr('مالقيتش كلمات بالبيانات دي. جرب تعدل الاسم أو تشيل الفنان.');
        } else if (_service.lastFailed.isNotEmpty) {
          _message = tr('مصادر ماردتش: ${_service.lastFailed.join(", ")}');
        }
      });
    } on LyricsException catch (e) {
      if (mounted) setState(() => _message = tr(e.message));
    } catch (e) {
      if (mounted) setState(() => _message = tr('حصل خطأ: $e'));
    } finally {
      if (mounted) setState(() => _searching = false);
    }
  }

  Future<void> _pick(LyricsCandidate c) async {
    try {
      final title = _title.text.trim();
      final artist = _artist.text.trim();
      final year = _year.text.trim();
      await db.saveLyrics(
        LyricsCompanion(
          songId: Value(widget.song.id),
          plain: Value(c.plain),
          synced: Value(c.synced),
          source: Value(c.source.toLowerCase()),
          fetchedAtMs: Value(DateTime.now().millisecondsSinceEpoch),
          textN: Value(normalizeArabic('$title $artist ${c.plain}')),
          title: Value(title),
          artistName: Value(artist.isEmpty ? null : artist),
          releaseYear: Value(year.isEmpty ? null : year),
        ),
      );
      await LyricsFileWriter.write(widget.song, c.plain, c.synced);
      _saved = true;
      if (!mounted) return;
      await Navigator.of(context).push<void>(
        MaterialPageRoute<void>(builder: (_) => LyricsPage(song: widget.song)),
      );
    } catch (e) {
      if (mounted) setState(() => _message = tr('تعذر الحفظ: $e'));
    }
  }

  String _fmt(int s) => '${s ~/ 60}:${(s % 60).toString().padLeft(2, '0')}';

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return PopScope(
      canPop: false,
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop) Navigator.of(context).pop(_saved);
      },
      child: Scaffold(
      appBar: AppBar(title: Text(tr('جلب الكلمات'))),
      body: ListView(
        padding: const EdgeInsets.fromLTRB(20, 8, 20, 32),
        children: [
          Form(
            key: _form,
            child: Column(
              children: [
                TextFormField(
                  controller: _title,
                  textInputAction: TextInputAction.next,
                  decoration: InputDecoration(
                    labelText: tr('اسم الأغنية (مطلوب)'),
                    prefixIcon: Icon(Icons.music_note_rounded),
                  ),
                  validator: (v) =>
                      (v ?? '').trim().isEmpty ? tr('اكتب اسم الأغنية') : null,
                ),
                SizedBox(height: 12),
                TextFormField(
                  controller: _artist,
                  textInputAction: TextInputAction.next,
                  decoration: InputDecoration(
                    labelText: tr('الفنان (اختياري)'),
                    prefixIcon: Icon(Icons.person_rounded),
                  ),
                ),
                SizedBox(height: 12),
                Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Expanded(
                      child: TextFormField(
                        controller: _album,
                        textInputAction: TextInputAction.next,
                        decoration: InputDecoration(
                          labelText: tr('الألبوم (اختياري)'),
                        ),
                      ),
                    ),
                    SizedBox(width: 12),
                    SizedBox(
                      width: 130,
                      child: TextFormField(
                        controller: _year,
                        keyboardType: TextInputType.number,
                        inputFormatters: [
                          FilteringTextInputFormatter.digitsOnly,
                          LengthLimitingTextInputFormatter(4),
                        ],
                        decoration: InputDecoration(labelText: tr('السنة')),
                        validator: (v) {
                          final t = (v ?? '').trim();
                          return t.isEmpty || t.length == 4 ? null : tr('4 أرقام');
                        },
                      ),
                    ),
                  ],
                ),
                SizedBox(height: 16),
                FilledButton.icon(
                  onPressed: _searching ? null : _search,
                  icon: Icon(Icons.search_rounded),
                  label: Text(_searching ? tr('بدور...') : tr('دوّر على الكلمات')),
                ),
              ],
            ),
          ),
          if (_searching)
            Padding(
              padding: EdgeInsets.all(24),
              child: Center(child: CircularProgressIndicator()),
            ),
          if (_message != null)
            Padding(
              padding: EdgeInsets.only(top: 16),
              child: Text(_message!, textAlign: TextAlign.center),
            ),
          if (_results != null && _results!.isNotEmpty) ...[
            Padding(
              padding: EdgeInsets.fromLTRB(4, 20, 4, 8),
              child: Text(
                tr('اختار النسخة الصح (${_results!.length})'),
                style: Theme.of(context).textTheme.titleSmall,
              ),
            ),
            Align(
              alignment: AlignmentDirectional.centerStart,
              child: TextButton.icon(
                onPressed: _searching ? null : () => _search(refresh: true),
                icon: Icon(Icons.refresh_rounded, size: 18),
                label: Text(tr('بحث جديد (من غير الحفظ)')),
              ),
            ),
            for (final c in _results!)
              Padding(
                padding: EdgeInsets.only(bottom: 10),
                child: Material(
                  color: scheme.surfaceContainer,
                  borderRadius: BorderRadius.circular(20),
                  clipBehavior: Clip.antiAlias,
                  child: InkWell(
                    onTap: () => _pick(c),
                    child: Padding(
                      padding: EdgeInsets.all(16),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Row(
                            children: [
                              Expanded(
                                child: Text(
                                  c.track,
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: TextStyle(fontWeight: FontWeight.w700),
                                ),
                              ),
                              SizedBox(width: 8),
                              Container(
                                padding: EdgeInsets.symmetric(
                                  horizontal: 10,
                                  vertical: 3,
                                ),
                                decoration: BoxDecoration(
                                  color: scheme.primaryContainer,
                                  borderRadius: BorderRadius.circular(20),
                                ),
                                child: Text(
                                  c.source,
                                  style: TextStyle(
                                    fontSize: 12,
                                    color: scheme.onPrimaryContainer,
                                  ),
                                ),
                              ),
                            ],
                          ),
                          SizedBox(height: 2),
                          Text(
                            [
                              if (c.artist.isNotEmpty) c.artist,
                              if (c.album.isNotEmpty) c.album,
                              if (c.seconds > 0) _fmt(c.seconds),
                              if (c.synced != null) tr('متزامنة'),
                            ].join(' • '),
                            style: Theme.of(context).textTheme.bodySmall,
                          ),
                          SizedBox(height: 8),
                          Text(
                            c.plain.split('\n').take(2).join('\n'),
                            maxLines: 2,
                            overflow: TextOverflow.ellipsis,
                          ),
                        ],
                      ),
                    ),
                  ),
                ),
              ),
          ],
        ],
      ),
      ),
    );
  }
}
