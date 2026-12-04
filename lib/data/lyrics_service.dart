import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:http/http.dart' as http;

import 'database.dart';
import 'lyrics_sources.dart';

class LyricsResult {
  const LyricsResult({required this.plain, this.synced, required this.source});

  /// Lyrics without time stamps.
  final String plain;

  /// LRC text with [mm:ss.xx] stamps, when available.
  final String? synced;

  /// One of: lrc (file next to the song), tag (inside the file), lrclib.
  final String source;
}

class LyricsException implements Exception {
  LyricsException(this.message);
  final String message;

  @override
  String toString() => message;
}

class LrcLine {
  const LrcLine(this.time, this.text);
  final Duration time;
  final String text;
}

final RegExp _stamp = RegExp(r'\[(\d+):(\d+(?:\.\d+)?)\]');

bool looksSynced(String text) => _stamp.hasMatch(text);

/// Removes [mm:ss.xx] stamps and other [tags] from LRC text.
String stripLrc(String text) {
  return text
      .split('\n')
      .map((l) => l.replaceAll(RegExp(r'\[[^\]]*\]'), '').trim())
      .where((l) => l.isNotEmpty)
      .join('\n');
}

List<LrcLine> parseLrc(String text) {
  final out = <LrcLine>[];
  for (final raw in text.split('\n')) {
    final stamps = _stamp.allMatches(raw).toList();
    if (stamps.isEmpty) continue;
    final line = raw.replaceAll(RegExp(r'\[[^\]]*\]'), '').trim();
    for (final m in stamps) {
      final min = int.parse(m.group(1)!);
      final sec = double.parse(m.group(2)!);
      out.add(LrcLine(
        Duration(milliseconds: (min * 60000 + sec * 1000).round()),
        line,
      ));
    }
  }
  out.sort((a, b) => a.time.compareTo(b.time));
  return out;
}

/// One answer from LRCLIB, shown in the list so the user can pick.
class LyricsCandidate {
  const LyricsCandidate({
    required this.track,
    required this.artist,
    required this.album,
    required this.seconds,
    required this.plain,
    this.synced,
    this.source = 'LRCLIB',
    this.url = '',
  });

  /// Where the answer came from: LRCLIB, Genius, lyricsat, ...
  final String source;
  final String url;
  final String track;
  final String artist;
  final String album;
  final int seconds;
  final String plain;
  final String? synced;
}

class LyricsService {
  static const String _userAgent =
      'MusicControl/0.1.0 (https://github.com/NadiNasserMass3od/MusicControl)';

  /// Lyrics already on the phone: a .lrc file next to the song first,
  /// then lyrics embedded in the file (MP3 ID3 USLT).
  Future<LyricsResult?> loadLocal(Song song) async {
    try {
      final dot = song.path.lastIndexOf('.');
      if (dot > 0) {
        final lrc = File('${song.path.substring(0, dot)}.lrc');
        if (lrc.existsSync()) {
          final text = utf8.decode(lrc.readAsBytesSync(), allowMalformed: true);
          if (text.trim().isNotEmpty) return _fromText(text, 'lrc');
        }
      }
      if (song.path.toLowerCase().endsWith('.mp3')) {
        final tag = _readId3Lyrics(File(song.path));
        if (tag != null && tag.trim().isNotEmpty) return _fromText(tag, 'tag');
      }
    } catch (_) {
      // Unreadable file: treat as no local lyrics.
    }
    return null;
  }

  LyricsResult _fromText(String text, String source) {
    if (looksSynced(text)) {
      return LyricsResult(plain: stripLrc(text), synced: text, source: source);
    }
    return LyricsResult(plain: text.trim(), source: source);
  }

  /// Asks LRCLIB. Only called when the user taps the fetch button.
  Future<LyricsResult?> fetchOnline(Song song) async {
    final headers = {'User-Agent': _userAgent};
    final seconds = (song.durationMs / 1000).round();
    final params = {
      'track_name': song.title,
      'artist_name': song.artist,
      if (song.album.isNotEmpty) 'album_name': song.album,
      if (seconds > 0) 'duration': '$seconds',
    };
    try {
      if (song.artist.isNotEmpty) {
        final r = await http
            .get(Uri.https('lrclib.net', '/api/get', params), headers: headers)
            .timeout(const Duration(seconds: 15));
        _checkRate(r);
        if (r.statusCode == 200) {
          final res = _fromJson(
            jsonDecode(utf8.decode(r.bodyBytes)) as Map<String, dynamic>,
          );
          if (res != null) return res;
        } else if (r.statusCode != 404) {
          throw LyricsException('الخدمة رجعت خطأ (${r.statusCode})');
        }
      }
      final search = await http
          .get(
            Uri.https('lrclib.net', '/api/search', {
              'track_name': song.title,
              if (song.artist.isNotEmpty) 'artist_name': song.artist,
            }),
            headers: headers,
          )
          .timeout(const Duration(seconds: 15));
      _checkRate(search);
      if (search.statusCode != 200) {
        throw LyricsException('الخدمة رجعت خطأ (${search.statusCode})');
      }
      final list = jsonDecode(utf8.decode(search.bodyBytes)) as List<dynamic>;
      if (list.isEmpty) return null;
      Map<String, dynamic>? best;
      for (final e in list) {
        final m = e as Map<String, dynamic>;
        final d = (m['duration'] as num?)?.toDouble() ?? 0;
        if (seconds > 0 && (d - seconds).abs() <= 3) {
          best = m;
          break;
        }
      }
      return _fromJson(best ?? list.first as Map<String, dynamic>);
    } on LyricsException {
      rethrow;
    } on SocketException {
      throw LyricsException('مفيش اتصال بالإنترنت');
    } on http.ClientException {
      throw LyricsException('مفيش اتصال بالإنترنت');
    } on FormatException {
      throw LyricsException('رد الخدمة مش مفهوم');
    }
  }

  /// Searches LRCLIB with the fields the user typed. Returns every answer
  /// that has lyrics, best first.
  /// Sources that did not answer in the last [searchOnline] call.
  List<String> lastFailed = const [];

  /// True when the last answer came from the phone's cache.
  bool lastFromCache = false;

  /// LRCLIB first (synced lyrics), then the Arabic web sources. The merged
  /// answer is cached on the phone, so a song is only looked up once.
  Future<List<LyricsCandidate>> searchOnline({
    required String title,
    String artist = '',
    String album = '',
    bool refresh = false,
    int durationSec = 0,
  }) async {
    final key = LyricsCache.keyFor(title, artist, album);
    lastFailed = const [];
    lastFromCache = false;
    if (!refresh) {
      final cached = await LyricsCache.read(key);
      if (cached != null && cached.isNotEmpty) {
        lastFromCache = true;
        return cached;
      }
    }
    final all = <LyricsCandidate>[];
    LyricsException? lrcError;
    final web = WebLyricsSources.search(title, artist);
    try {
      all.addAll(await _searchLrclib(title: title, artist: artist, album: album));
    } on LyricsException catch (e) {
      lrcError = e;
    }
    // LRCLIB stores many Arabic songs under Latin names, so an Arabic query
    // finds nothing. Deezer gives the Latin title and artist for it.
    var names = <(String, String)>[];
    try {
      names = await _deezerNames(title, artist, album);
      for (final n in names) {
        try {
          all.addAll(await _searchLrclib(title: n.$1, artist: n.$2, freeText: '${n.$1} ${n.$2}'));
          // Typed fields as filters: the real artist spelling plus the album.
          all.addAll(await _searchLrclib(title: n.$1, artist: n.$2, album: album));
        } on LyricsException catch (e) {
          lrcError ??= e;
        }
      }
    } catch (_) {
      // Deezer unreachable: the other sources still count.
    }
    if (all.isEmpty) {
      try {
        all.addAll(await _transliterated(title, names, artist));
      } on LyricsException catch (e) {
        lrcError ??= e;
      }
    }
    final w = await web;
    all.addAll(w.candidates);
    lastFailed = w.failed;
    // Same lyrics from two places: keep the first.
    final seen = <String>{};
    final unique = <LyricsCandidate>[];
    for (final c in all) {
      if (seen.add(c.plain.replaceAll(RegExp(r'\s+'), ' ').trim())) unique.add(c);
    }
    // LRCLIB answers whose length matches the file come first, then synced.
    int rank(LyricsCandidate c) {
      var r = 0;
      if (durationSec > 0 && c.seconds > 0 && (c.seconds - durationSec).abs() <= 3) r -= 2;
      if (c.synced != null) r -= 1;
      return r;
    }

    final indexed = unique.asMap().entries.toList()
      ..sort((a, b) {
        final d = rank(a.value).compareTo(rank(b.value));
        return d != 0 ? d : a.key.compareTo(b.key);
      });
    final out = [for (final e in indexed) e.value];
    if (out.isEmpty && lrcError != null && w.candidates.isEmpty) throw lrcError;
    if (out.isNotEmpty) await LyricsCache.write(key, out);
    return out;
  }

  /// Latin title and artist for a song, from Deezer's public search. The
  /// typed artist and album are used first, then relaxed one by one.
  Future<List<(String, String)>> _deezerNames(String title, String artist,
      [String album = '']) async {
    final queries = <String>[
      '$artist $title'.trim(),
      if (artist.isNotEmpty) title,
      if (album.isNotEmpty) '$album $artist'.trim(),
    ];
    for (final q in queries) {
      final r = await http
          .get(
            Uri.https('api.deezer.com', '/search', {'q': q, 'limit': '5'}),
            headers: {'User-Agent': _userAgent},
          )
          .timeout(const Duration(seconds: 12));
      if (r.statusCode != 200) continue;
      final data = (jsonDecode(utf8.decode(r.bodyBytes)) as Map<String, dynamic>)['data'];
      if (data is! List || data.isEmpty) continue;
      final out = <(String, String)>[];
      final seen = <String>{};
      for (final e in data) {
        final m = e as Map<String, dynamic>;
        final t = ((m['title_short'] ?? m['title']) as String?)?.trim() ?? '';
        final a = ((m['artist'] as Map<String, dynamic>?)?['name'] as String?)?.trim() ?? '';
        if (t.isEmpty || !seen.add('${t.toLowerCase()}|${a.toLowerCase()}')) continue;
        out.add((t, a));
        if (out.length >= 3) break;
      }
      if (out.isNotEmpty) return out;
    }
    return const [];
  }

  // ---- Latin letters to Arabic, for songs stored under Arabic titles ------

  static const Map<String, List<String>> _digitLetters = {
    '2': ['ء'], '3': ['ع'], '5': ['خ'], '6': ['ط'], '7': ['ح'], '8': ['غ'], '9': ['ق'],
  };
  static const List<List<String>> _pairs = [
    ['sh', 'ش'], ['kh', 'خ'], ['gh', 'غ'], ['th', 'ث'], ['ch', 'تش'],
    ['ee', 'ي'], ['oo', 'و'], ['ou', 'و'],
  ];
  static const Map<String, String> _letters = {
    'b': 'ب', 't': 'ت', 'g': 'ج', 'j': 'ج', 'd': 'د', 'r': 'ر', 'z': 'ز', 's': 'س',
    'f': 'ف', 'q': 'ق', 'k': 'ك', 'l': 'ل', 'm': 'م', 'n': 'ن', 'h': 'ه', 'w': 'و',
    'y': 'ي', 'v': 'ف', 'p': 'ب', 'c': 'ك', 'x': 'كس',
  };

  /// Several likely Arabic spellings of one Latin word ("Aaloly" gives
  /// "قالولي" among them). Vowels are guessed, so more than one is returned.
  static List<String> arabicVariants(String word, {int cap = 6}) {
    final w = word.toLowerCase();
    final parts = <List<String>>[];
    var i = 0;
    const vowels = 'aeiou';
    while (i < w.length) {
      final c = w[i];
      if (_digitLetters.containsKey(c)) {
        parts.add(_digitLetters[c]!);
        i++;
        continue;
      }
      var hit = false;
      for (final p in _pairs) {
        if (w.startsWith(p[0], i)) {
          parts.add([p[1]]);
          i += p[0].length;
          hit = true;
          break;
        }
      }
      if (hit) continue;
      if (vowels.contains(c)) {
        var j = i;
        while (j < w.length && vowels.contains(w[j])) {
          j++;
        }
        final run = w.substring(i, j);
        final first = i == 0;
        List<String> opts;
        if (first && run.contains('a')) {
          opts = run.length > 1 ? ['ا', 'قا', 'عا', 'أ'] : ['ا', 'ق', 'ع', 'أ'];
        } else if (first) {
          opts = ['ا', 'أ', 'إ'];
        } else if (run.contains('o') || run.contains('u')) {
          opts = ['و'];
        } else if (run.contains('e') || run.contains('i')) {
          opts = ['ي', ''];
        } else {
          opts = ['', 'ا'];
        }
        parts.add(opts);
        i = j;
        continue;
      }
      parts.add([_letters[c] ?? c]);
      i++;
    }
    var acc = <String>[''];
    for (final p in parts) {
      final next = <String>[];
      for (final a in acc) {
        for (final o in p) {
          next.add('$a$o');
        }
      }
      acc = next.length > 200 ? next.sublist(0, 200) : next;
    }
    return acc.toSet().take(cap).toList();
  }

  /// Latin name without vowels, so "Amer Mounib", "Ameer Mounib" and
  /// "3amr Mounib" all compare equal.
  static String _skeleton(String s) => s
      .toLowerCase()
      .replaceAll(RegExp(r'[^a-z\u0600-\u06ff]'), '')
      .replaceAll(RegExp(r'[aeiouy]'), '');

  static bool _sameArtist(String a, String b) {
    final x = _skeleton(a);
    final y = _skeleton(b);
    if (x.isEmpty || y.isEmpty) return false;
    return x == y || x.contains(y) || y.contains(x);
  }

  /// A Latin title finds nothing when LRCLIB has the song under an Arabic
  /// title. Try Arabic spellings of the title's words and keep only answers
  /// by the same artist (the one the user typed or the one Deezer knows).
  Future<List<LyricsCandidate>> _transliterated(
    String title,
    List<(String, String)> names,
    String userArtist,
  ) async {
    final latin = RegExp(r'[A-Za-z0-9]');
    final words = <String>{
      for (final t in [title, ...names.map((n) => n.$1)])
        ...t.split(RegExp(r'\s+')).where((w) => w.length >= 3 && latin.hasMatch(w)),
    }.toList()
      ..sort((a, b) => b.length.compareTo(a.length));
    if (words.isEmpty) return const [];
    final artists = <String>{
      ...names.map((n) => n.$2),
      userArtist,
    }.where((a) => a.trim().isNotEmpty).toList();
    final queries = <String>{};
    for (final w in words.take(2)) {
      queries.addAll(arabicVariants(w));
    }
    final out = <LyricsCandidate>[];
    final seen = <String>{};
    await Future.wait(queries.take(14).map((q) async {
      try {
        for (final c in await _searchLrclib(title: q, freeText: q)) {
          if (artists.isNotEmpty && !artists.any((a) => _sameArtist(a, c.artist))) continue;
          if (seen.add('${c.track}|${c.artist}|${c.seconds}')) out.add(c);
        }
      } catch (_) {}
    }));
    return out;
  }

  Future<List<LyricsCandidate>> _searchLrclib({
    required String title,
    String artist = '',
    String album = '',
    String? freeText,
  }) async {
    final headers = {'User-Agent': _userAgent};
    Future<List<dynamic>> run(Map<String, String> params) async {
      final r = await http
          .get(Uri.https('lrclib.net', '/api/search', params), headers: headers)
          .timeout(const Duration(seconds: 15));
      _checkRate(r);
      if (r.statusCode != 200) {
        throw LyricsException('الخدمة رجعت خطأ (${r.statusCode})');
      }
      return jsonDecode(utf8.decode(r.bodyBytes)) as List<dynamic>;
    }

    try {
      var list = freeText != null
          ? await run({'q': freeText})
          : await run({
              'track_name': title,
              if (artist.isNotEmpty) 'artist_name': artist,
              if (album.isNotEmpty) 'album_name': album,
            });
      if (list.isEmpty) {
        // Looser: one free-text query.
        list = await run({'q': '$title $artist'.trim()});
      }
      final out = <LyricsCandidate>[];
      for (final e in list) {
        final m = e as Map<String, dynamic>;
        if (m['instrumental'] == true) continue;
        final plain = (m['plainLyrics'] as String?)?.trim() ?? '';
        final synced = (m['syncedLyrics'] as String?)?.trim() ?? '';
        if (plain.isEmpty && synced.isEmpty) continue;
        out.add(
          LyricsCandidate(
            track: (m['trackName'] as String?) ?? '',
            artist: (m['artistName'] as String?) ?? '',
            album: (m['albumName'] as String?) ?? '',
            seconds: ((m['duration'] as num?) ?? 0).round(),
            plain: plain.isNotEmpty ? plain : stripLrc(synced),
            synced: synced.isEmpty ? null : synced,
          ),
        );
      }
      // Synced lyrics first.
      out.sort((a, b) => (b.synced != null ? 1 : 0) - (a.synced != null ? 1 : 0));
      return out;
    } on SocketException {
      throw LyricsException('مفيش اتصال بالإنترنت');
    } on http.ClientException {
      throw LyricsException('مفيش اتصال بالإنترنت');
    } on FormatException {
      throw LyricsException('رد الخدمة مش مفهوم');
    }
  }

  void _checkRate(http.Response r) {
    if (r.statusCode == 429) {
      final wait = int.tryParse(r.headers['retry-after'] ?? '');
      throw LyricsException(
        wait == null
            ? 'الخدمة مشغولة، جرب بعد شوية'
            : 'الخدمة مشغولة، جرب بعد $wait ثانية',
      );
    }
  }

  LyricsResult? _fromJson(Map<String, dynamic> m) {
    if (m['instrumental'] == true) {
      throw LyricsException('الأغنية دي موسيقى بدون كلمات');
    }
    final plain = (m['plainLyrics'] as String?)?.trim() ?? '';
    final synced = (m['syncedLyrics'] as String?)?.trim() ?? '';
    if (plain.isEmpty && synced.isEmpty) return null;
    return LyricsResult(
      plain: plain.isNotEmpty ? plain : stripLrc(synced),
      synced: synced.isEmpty ? null : synced,
      source: 'lrclib',
    );
  }

  // Minimal ID3v2.3/2.4 reader for the USLT (unsynchronised lyrics) frame.
  String? _readId3Lyrics(File file) {
    final raf = file.openSync();
    try {
      final head = raf.readSync(10);
      if (head.length < 10 || head[0] != 0x49 || head[1] != 0x44 || head[2] != 0x33) {
        return null;
      }
      final version = head[3];
      if (version != 3 && version != 4) return null;
      final size = (head[6] << 21) | (head[7] << 14) | (head[8] << 7) | head[9];
      // Tags with big embedded pictures are skipped, reading them is slow.
      if (size <= 0 || size > 3 * 1024 * 1024) return null;
      final data = raf.readSync(size);
      var pos = 0;
      while (pos + 10 <= data.length) {
        if (data[pos] == 0) break;
        final id = String.fromCharCodes(data.sublist(pos, pos + 4));
        final fs = version == 4
            ? (data[pos + 4] << 21) |
                (data[pos + 5] << 14) |
                (data[pos + 6] << 7) |
                data[pos + 7]
            : (data[pos + 4] << 24) |
                (data[pos + 5] << 16) |
                (data[pos + 6] << 8) |
                data[pos + 7];
        final start = pos + 10;
        final end = start + fs;
        if (fs <= 0 || end > data.length) break;
        if (id == 'USLT') {
          return _decodeUslt(Uint8List.fromList(data.sublist(start, end)));
        }
        pos = end;
      }
      return null;
    } finally {
      raf.closeSync();
    }
  }

  String? _decodeUslt(Uint8List b) {
    if (b.length < 5) return null;
    final enc = b[0];
    var i = 4; // encoding byte + 3 language bytes
    final wide = enc == 1 || enc == 2;
    // Skip the content descriptor, which ends with a terminator.
    if (wide) {
      while (i + 1 < b.length && !(b[i] == 0 && b[i + 1] == 0)) {
        i += 2;
      }
      i += 2;
    } else {
      while (i < b.length && b[i] != 0) {
        i++;
      }
      i += 1;
    }
    if (i >= b.length) return null;
    final text = b.sublist(i);
    switch (enc) {
      case 0:
        return latin1.decode(text);
      case 3:
        return utf8.decode(text, allowMalformed: true);
      default:
        return _utf16(text, enc == 2);
    }
  }

  String _utf16(Uint8List t, bool bigEndian) {
    var i = 0;
    var be = bigEndian;
    if (t.length >= 2 && t[0] == 0xFF && t[1] == 0xFE) {
      be = false;
      i = 2;
    } else if (t.length >= 2 && t[0] == 0xFE && t[1] == 0xFF) {
      be = true;
      i = 2;
    }
    final units = <int>[];
    for (; i + 1 < t.length; i += 2) {
      units.add(be ? (t[i] << 8) | t[i + 1] : (t[i + 1] << 8) | t[i]);
    }
    return String.fromCharCodes(units);
  }
}
