import 'dart:convert';
import 'dart:io';

import 'package:http/http.dart' as http;
import 'package:path_provider/path_provider.dart';

import '../core/arabic_normalizer.dart';
import 'lyrics_service.dart';

/// Result of a web lookup: what was found and which sources did not answer.
class WebLookup {
  WebLookup(this.candidates, this.failed);
  final List<LyricsCandidate> candidates;
  final List<String> failed;
}

// ---- HTML text extraction ------------------------------------------------

String _unescape(String s) {
  const named = {
    '&nbsp;': ' ',
    '&amp;': '&',
    '&lt;': '<',
    '&gt;': '>',
    '&quot;': '"',
    '&#39;': "'",
    '&apos;': "'",
    '&rlm;': '',
    '&lrm;': '',
  };
  var out = s;
  named.forEach((k, v) => out = out.replaceAll(k, v));
  out = out.replaceAllMapped(RegExp(r'&#x([0-9a-fA-F]+);'), (m) {
    return String.fromCharCode(int.parse(m.group(1)!, radix: 16));
  });
  out = out.replaceAllMapped(RegExp(r'&#(\d+);'), (m) {
    return String.fromCharCode(int.parse(m.group(1)!));
  });
  return out;
}

/// HTML to trimmed text lines. Scripts, styles and tables are dropped.
List<String> htmlToLines(String html) {
  var h = html.replaceAll(RegExp(r'<!--.*?-->', dotAll: true), '');
  for (final tag in ['script', 'style', 'table', 'nav', 'footer', 'noscript', 'iframe']) {
    h = h.replaceAll(
      RegExp('<$tag\\b[^>]*>.*?</$tag\\s*>', dotAll: true, caseSensitive: false),
      '',
    );
  }
  h = h.replaceAll(RegExp(r'<br\s*/?>', caseSensitive: false), '\n');
  h = h.replaceAll(
    RegExp(r'</(p|div|h[1-6]|li|tr|blockquote|section|article)\s*>', caseSensitive: false),
    '\n',
  );
  h = h.replaceAll(RegExp(r'<[^>]+>'), '');
  h = _unescape(h).replaceAll('\u00a0', ' ').replaceAll('\u200f', '').replaceAll('\u200e', '');
  return h
      .split('\n')
      .map((l) => l.replaceAll(RegExp(r'[ \t]+'), ' ').trim())
      .toList();
}

int _chars(List<String> l) => l.fold(0, (a, b) => a + b.length);

/// Finds the lyrics inside a page body: the biggest run of short lines
/// (prose paragraphs are long, lyric lines are short). Nothing is added.
String? extractLyrics(String html, {int maxLine = 90, int minLines = 6}) {
  final lines = htmlToLines(html);
  var best = <String>[];
  var cur = <String>[];
  void flush() {
    if (cur.length >= minLines && _chars(cur) > _chars(best)) best = cur;
    cur = <String>[];
  }

  for (final l in lines) {
    if (l.isEmpty) continue;
    if (l.length <= maxLine) {
      cur.add(l);
    } else {
      flush();
    }
  }
  flush();
  if (best.isEmpty) return null;
  // A heading such as "كلمات اغنية ..." is the site's, not the song's.
  final out = [...best];
  while (out.isNotEmpty &&
      out.first.length < 70 &&
      (out.first.contains('كلمات') || out.first.toLowerCase().contains('lyrics'))) {
    out.removeAt(0);
  }
  if (out.length < minLines) return null;
  return out.join('\n');
}

// ---- Sources -------------------------------------------------------------

class WebLyricsSources {
  static const _ua = 'Mozilla/5.0 (Linux; Android 14; SM-M546B) AppleWebKit/537.36 '
      '(KHTML, like Gecko) Chrome/124.0.0.0 Mobile Safari/537.36';
  static const _headers = {
    'User-Agent': _ua,
    'Accept-Language': 'ar,en;q=0.8',
  };

  static Future<String> _get(Uri uri) async {
    final r = await http.get(uri, headers: _headers).timeout(const Duration(seconds: 15));
    if (r.statusCode != 200) throw HttpException('HTTP ${r.statusCode}');
    return utf8.decode(r.bodyBytes, allowMalformed: true);
  }

  static bool _titleMatches(String found, String wanted) {
    final w = normalizeArabic(wanted);
    if (w.isEmpty) return true;
    return normalizeArabic(found).contains(w);
  }

  /// Genius: search API, then the lyrics boxes of the song page.
  static Future<List<LyricsCandidate>> _genius(String title, String artist) async {
    final body = await _get(Uri.https('genius.com', '/api/search/multi', {'q': '$title $artist'.trim()}));
    final json = jsonDecode(body) as Map<String, dynamic>;
    final sections = ((json['response'] as Map<String, dynamic>?)?['sections'] as List<dynamic>?) ?? const [];
    final hits = <Map<String, dynamic>>[];
    final seen = <String>{};
    for (final s in sections) {
      for (final h in ((s as Map<String, dynamic>)['hits'] as List<dynamic>? ?? const [])) {
        final hit = h as Map<String, dynamic>;
        if (hit['type'] != 'song') continue;
        final r = hit['result'] as Map<String, dynamic>;
        final url = r['url'] as String? ?? '';
        if (url.isEmpty || !seen.add(url)) continue;
        if (!_titleMatches('${r['full_title']}', title)) continue;
        hits.add(r);
      }
    }
    final out = <LyricsCandidate>[];
    for (final r in hits.take(3)) {
      final page = await _get(Uri.parse(r['url'] as String));
      final text = _geniusLyrics(page);
      if (text == null) continue;
      out.add(LyricsCandidate(
        track: (r['title'] as String?) ?? title,
        artist: (r['artist_names'] as String?) ?? '',
        album: '',
        seconds: 0,
        plain: text,
        source: 'Genius',
        url: r['url'] as String,
      ));
    }
    return out;
  }

  static String? _geniusLyrics(String page) {
    const marker = 'data-lyrics-container="true"';
    var i = page.indexOf(marker);
    if (i < 0) return null;
    final parts = <String>[];
    while (i >= 0) {
      final start = page.indexOf('>', i) + 1;
      var end = page.indexOf(marker, start);
      final footer = page.indexOf('LyricsFooter', start);
      if (footer >= 0 && (end < 0 || footer < end)) end = footer;
      parts.add(page.substring(start, end < 0 ? page.length : end));
      i = page.indexOf(marker, start);
    }
    final lines = htmlToLines(parts.join('<br>'));
    final cleaned = <String>[];
    for (final l in lines) {
      if (RegExp(r'^\d+\s+Contributors?$', caseSensitive: false).hasMatch(l)) continue;
      if (RegExp(r'^You might also like$', caseSensitive: false).hasMatch(l)) continue;
      if (RegExp(r'^\d*\s*Embed$', caseSensitive: false).hasMatch(l)) continue;
      cleaned.add(l);
    }
    // Keep blank lines between verses, trim the ends.
    final text = cleaned.join('\n').replaceAll(RegExp(r'\n{3,}'), '\n\n').trim();
    return text.length < 40 ? null : text;
  }

  /// Blogger blogs: their JSON feed has the posts with full text.
  static Future<List<LyricsCandidate>> _blogger(
    String host,
    String name,
    String title,
    String artist,
  ) async {
    final body = await _get(Uri.https(host, '/feeds/posts/default', {
      'q': '$title $artist'.trim(),
      'alt': 'json',
      'max-results': '4',
    }));
    final json = jsonDecode(body) as Map<String, dynamic>;
    final entries = ((json['feed'] as Map<String, dynamic>?)?['entry'] as List<dynamic>?) ?? const [];
    final out = <LyricsCandidate>[];
    for (final e in entries) {
      final m = e as Map<String, dynamic>;
      final postTitle = ((m['title'] as Map<String, dynamic>?)?[r'$t'] as String?) ?? '';
      if (!_titleMatches(postTitle, title)) continue;
      final content = ((m['content'] as Map<String, dynamic>?)?[r'$t'] as String?) ?? '';
      final text = extractLyrics(content);
      if (text == null) continue;
      String url = '';
      for (final l in (m['link'] as List<dynamic>? ?? const [])) {
        final lm = l as Map<String, dynamic>;
        if (lm['rel'] == 'alternate') url = (lm['href'] as String?) ?? '';
      }
      out.add(LyricsCandidate(
        track: postTitle,
        artist: artist,
        album: '',
        seconds: 0,
        plain: text,
        source: name,
        url: url,
      ));
      if (out.length >= 2) break;
    }
    return out;
  }

  /// WordPress sites: the REST API has the posts with full text.
  static Future<List<LyricsCandidate>> _wordpress(
    String host,
    String name,
    String title,
    String artist,
  ) async {
    final body = await _get(Uri.https(host, '/wp-json/wp/v2/posts', {
      'search': '$title $artist'.trim(),
      'per_page': '4',
    }));
    final list = jsonDecode(body) as List<dynamic>;
    final out = <LyricsCandidate>[];
    for (final e in list) {
      final m = e as Map<String, dynamic>;
      final postTitle = _unescape(
        ((m['title'] as Map<String, dynamic>?)?['rendered'] as String?) ?? '',
      );
      if (!_titleMatches(postTitle, title)) continue;
      final content = ((m['content'] as Map<String, dynamic>?)?['rendered'] as String?) ?? '';
      final text = extractLyrics(content);
      if (text == null) continue;
      out.add(LyricsCandidate(
        track: postTitle,
        artist: artist,
        album: '',
        seconds: 0,
        plain: text,
        source: name,
        url: (m['link'] as String?) ?? '',
      ));
      if (out.length >= 2) break;
    }
    return out;
  }

  /// Asks every web source at the same time. A source that fails or is slow
  /// only lands in [WebLookup.failed].
  static Future<WebLookup> search(String title, String artist) async {
    final jobs = <String, Future<List<LyricsCandidate>>>{
      'Genius': _genius(title, artist),
      'lyricsat': _wordpress('lyricsat.com', 'lyricsat', title, artist),
      'lyrics-arabic': _blogger('www.lyrics-arabic.com', 'lyrics-arabic', title, artist),
      'sandid': _blogger('www.sandid.info', 'sandid', title, artist),
    };
    final found = <LyricsCandidate>[];
    final failed = <String>[];
    await Future.wait(
      jobs.entries.map((e) async {
        try {
          found.addAll(await e.value.timeout(const Duration(seconds: 40)));
        } catch (_) {
          failed.add(e.key);
        }
      }),
    );
    // Stable order: the order of the sources above.
    final order = jobs.keys.toList();
    found.sort((a, b) => order.indexOf(a.source).compareTo(order.indexOf(b.source)));
    return WebLookup(found, failed);
  }
}

// ---- Local cache ---------------------------------------------------------

/// Search answers saved on the phone, so a song is only looked up once.
class LyricsCache {
  static Future<File> _file(String key) async {
    final dir = await getApplicationSupportDirectory();
    final d = Directory('${dir.path}/lyrics_cache');
    if (!d.existsSync()) d.createSync(recursive: true);
    final safe = Uri.encodeComponent(key).replaceAll('%', '_');
    return File('${d.path}/${safe.length > 120 ? safe.substring(0, 120) : safe}.json');
  }

  static String keyFor(String title, String artist, String album) =>
      normalizeArabic('$title|$artist|$album');

  static Future<List<LyricsCandidate>?> read(String key) async {
    try {
      final f = await _file(key);
      if (!f.existsSync()) return null;
      final list = jsonDecode(f.readAsStringSync()) as List<dynamic>;
      return [
        for (final e in list)
          LyricsCandidate(
            track: (e as Map<String, dynamic>)['track'] as String,
            artist: e['artist'] as String,
            album: e['album'] as String,
            seconds: e['seconds'] as int,
            plain: e['plain'] as String,
            synced: e['synced'] as String?,
            source: e['source'] as String,
            url: (e['url'] as String?) ?? '',
          ),
      ];
    } catch (_) {
      return null;
    }
  }

  static Future<void> write(String key, List<LyricsCandidate> items) async {
    try {
      final f = await _file(key);
      f.writeAsStringSync(jsonEncode([
        for (final c in items)
          {
            'track': c.track,
            'artist': c.artist,
            'album': c.album,
            'seconds': c.seconds,
            'plain': c.plain,
            'synced': c.synced,
            'source': c.source,
            'url': c.url,
          },
      ]));
    } catch (_) {}
  }
}
