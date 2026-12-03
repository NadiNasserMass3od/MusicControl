import 'package:drift/drift.dart' show Value;
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../core/arabic_normalizer.dart';
import '../data/database.dart';
import '../data/lyrics_service.dart';
import '../data/queries.dart';
import '../main.dart';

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
          _message = 'مالقيتش كلمات بالبيانات دي. جرب تعدل الاسم أو تشيل الفنان.';
        } else if (_service.lastFailed.isNotEmpty) {
          _message = 'مصادر ماردتش: ${_service.lastFailed.join('، ')}';
        }
      });
    } on LyricsException catch (e) {
      if (mounted) setState(() => _message = e.message);
    } catch (e) {
      if (mounted) setState(() => _message = 'حصل خطأ: $e');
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
      if (mounted) Navigator.of(context).pop(true);
    } catch (e) {
      if (mounted) setState(() => _message = 'تعذر الحفظ: $e');
    }
  }

  String _fmt(int s) => '${s ~/ 60}:${(s % 60).toString().padLeft(2, '0')}';

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Scaffold(
      appBar: AppBar(title: const Text('جلب الكلمات')),
      body: ListView(
        padding: const EdgeInsets.fromLTRB(16, 8, 16, 32),
        children: [
          Form(
            key: _form,
            child: Column(
              children: [
                TextFormField(
                  controller: _title,
                  textInputAction: TextInputAction.next,
                  decoration: const InputDecoration(
                    labelText: 'اسم الأغنية (مطلوب)',
                    prefixIcon: Icon(Icons.music_note_rounded),
                  ),
                  validator: (v) =>
                      (v ?? '').trim().isEmpty ? 'اكتب اسم الأغنية' : null,
                ),
                const SizedBox(height: 12),
                TextFormField(
                  controller: _artist,
                  textInputAction: TextInputAction.next,
                  decoration: const InputDecoration(
                    labelText: 'الفنان (اختياري)',
                    prefixIcon: Icon(Icons.person_rounded),
                  ),
                ),
                const SizedBox(height: 12),
                Row(
                  children: [
                    Expanded(
                      child: TextFormField(
                        controller: _album,
                        textInputAction: TextInputAction.next,
                        decoration: const InputDecoration(
                          labelText: 'الألبوم (اختياري)',
                        ),
                      ),
                    ),
                    const SizedBox(width: 12),
                    SizedBox(
                      width: 130,
                      child: TextFormField(
                        controller: _year,
                        keyboardType: TextInputType.number,
                        inputFormatters: [
                          FilteringTextInputFormatter.digitsOnly,
                          LengthLimitingTextInputFormatter(4),
                        ],
                        decoration: const InputDecoration(labelText: 'السنة'),
                        validator: (v) {
                          final t = (v ?? '').trim();
                          return t.isEmpty || t.length == 4 ? null : '4 أرقام';
                        },
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 16),
                FilledButton.icon(
                  onPressed: _searching ? null : _search,
                  icon: const Icon(Icons.search_rounded),
                  label: Text(_searching ? 'بدور...' : 'دوّر على الكلمات'),
                ),
              ],
            ),
          ),
          if (_searching)
            const Padding(
              padding: EdgeInsets.all(24),
              child: Center(child: CircularProgressIndicator()),
            ),
          if (_message != null)
            Padding(
              padding: const EdgeInsets.only(top: 16),
              child: Text(_message!, textAlign: TextAlign.center),
            ),
          if (_results != null && _results!.isNotEmpty) ...[
            Padding(
              padding: const EdgeInsets.fromLTRB(4, 20, 4, 8),
              child: Text(
                'اختار النسخة الصح (${_results!.length})',
                style: Theme.of(context).textTheme.titleSmall,
              ),
            ),
            Align(
              alignment: AlignmentDirectional.centerStart,
              child: TextButton.icon(
                onPressed: _searching ? null : () => _search(refresh: true),
                icon: const Icon(Icons.refresh_rounded, size: 18),
                label: const Text('بحث جديد (من غير الحفظ)'),
              ),
            ),
            for (final c in _results!)
              Padding(
                padding: const EdgeInsets.only(bottom: 10),
                child: Material(
                  color: scheme.surfaceContainer,
                  borderRadius: BorderRadius.circular(20),
                  clipBehavior: Clip.antiAlias,
                  child: InkWell(
                    onTap: () => _pick(c),
                    child: Padding(
                      padding: const EdgeInsets.all(16),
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
                                  style: const TextStyle(fontWeight: FontWeight.w700),
                                ),
                              ),
                              const SizedBox(width: 8),
                              Container(
                                padding: const EdgeInsets.symmetric(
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
                          const SizedBox(height: 2),
                          Text(
                            [
                              if (c.artist.isNotEmpty) c.artist,
                              if (c.album.isNotEmpty) c.album,
                              if (c.seconds > 0) _fmt(c.seconds),
                              if (c.synced != null) 'متزامنة',
                            ].join(' • '),
                            style: Theme.of(context).textTheme.bodySmall,
                          ),
                          const SizedBox(height: 8),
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
    );
  }
}
