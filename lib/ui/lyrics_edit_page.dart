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

/// Form to type lyrics in by hand. Saved on the phone and searchable like the
/// fetched ones. Pops with true when saved.
class LyricsEditPage extends StatefulWidget {
  const LyricsEditPage({super.key, required this.song});

  final Song song;

  @override
  State<LyricsEditPage> createState() => _LyricsEditPageState();
}

class _LyricsEditPageState extends State<LyricsEditPage> {
  final _form = GlobalKey<FormState>();
  final _title = TextEditingController();
  final _artist = TextEditingController();
  final _year = TextEditingController();
  final _body = TextEditingController();
  bool _ready = false;
  bool _saving = false;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    final saved = await db.getLyrics(widget.song.id);
    _title.text = saved?.title ?? widget.song.title;
    _artist.text = saved?.artistName ?? widget.song.artist;
    _year.text = saved?.releaseYear ?? '';
    _body.text = saved == null ? '' : (saved.synced ?? saved.plain);
    if (mounted) setState(() => _ready = true);
  }

  @override
  void dispose() {
    _title.dispose();
    _artist.dispose();
    _year.dispose();
    _body.dispose();
    super.dispose();
  }

  Future<void> _save() async {
    if (!(_form.currentState?.validate() ?? false)) return;
    setState(() => _saving = true);
    try {
      final text = _body.text.trim();
      final synced = looksSynced(text);
      final plain = synced ? stripLrc(text) : text;
      final title = _title.text.trim();
      final artist = _artist.text.trim();
      final year = _year.text.trim();
      await db.saveLyrics(
        LyricsCompanion(
          songId: Value(widget.song.id),
          plain: Value(plain),
          synced: Value(synced ? text : null),
          source: Value('manual'),
          fetchedAtMs: Value(DateTime.now().millisecondsSinceEpoch),
          textN: Value(normalizeArabic('$title $artist $plain')),
          title: Value(title),
          artistName: Value(artist.isEmpty ? null : artist),
          releaseYear: Value(year.isEmpty ? null : year),
        ),
      );
      await LyricsFileWriter.write(widget.song, plain, synced ? text : null);
      if (mounted) Navigator.of(context).pop(true);
    } catch (e) {
      if (mounted) {
        setState(() => _saving = false);
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text(tr('تعذر الحفظ: $e'))),
        );
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: Text(tr('كتابة الكلمات'))),
      body: !_ready
          ? Center(child: CircularProgressIndicator())
          : Form(
              key: _form,
              child: ListView(
                padding: const EdgeInsets.fromLTRB(20, 8, 20, 32),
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
                  SizedBox(height: 14),
                  TextFormField(
                    controller: _artist,
                    textInputAction: TextInputAction.next,
                    decoration: InputDecoration(
                      labelText: tr('الفنان (اختياري)'),
                      prefixIcon: Icon(Icons.person_rounded),
                    ),
                  ),
                  SizedBox(height: 14),
                  TextFormField(
                    controller: _year,
                    keyboardType: TextInputType.number,
                    inputFormatters: [
                      FilteringTextInputFormatter.digitsOnly,
                      LengthLimitingTextInputFormatter(4),
                    ],
                    decoration: InputDecoration(
                      labelText: tr('سنة الإصدار (اختياري)'),
                      prefixIcon: Icon(Icons.calendar_month_rounded),
                    ),
                    validator: (v) {
                      final t = (v ?? '').trim();
                      if (t.isEmpty) return null;
                      return t.length == 4 ? null : tr('السنة 4 أرقام');
                    },
                  ),
                  SizedBox(height: 14),
                  TextFormField(
                    controller: _body,
                    minLines: 10,
                    maxLines: null,
                    keyboardType: TextInputType.multiline,
                    decoration: InputDecoration(
                      labelText: tr('الكلمات'),
                      alignLabelWithHint: true,
                    ),
                    validator: (v) =>
                        (v ?? '').trim().isEmpty ? tr('اكتب الكلمات') : null,
                  ),
                  SizedBox(height: 20),
                  FilledButton.icon(
                    onPressed: _saving ? null : _save,
                    icon: Icon(Icons.check_rounded),
                    label: Text(tr('حفظ')),
                  ),
                ],
              ),
            ),
    );
  }
}
