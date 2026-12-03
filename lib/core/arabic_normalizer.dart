/// Arabic-aware text normalisation. Used for BOTH what is stored in the
/// search index and what the user types, so the two always match.
///
/// Rules:
/// - strip tashkeel (harakat) and tatweel
/// - alef forms (أ إ آ ٱ) become ا
/// - hamza forms (ؤ ئ ء) are dropped
/// - ta marbuta ة becomes ه
/// - alef maqsura ى becomes ي
/// - Persian ک / ی become ك / ي
/// - Arabic-Indic and Persian digits become ASCII digits
/// - punctuation becomes a space, repeated spaces collapse, text is lowercased
/// - then a final ه is dropped (if letters remain) and the long vowels ا و ي are stripped from every word, leaving a
///   consonant skeleton (هو becomes ه). A word made only of those letters keeps
///   its letters, so it never turns into an empty token.
///
/// The original text is always stored separately for display; only the search
/// form goes through this.
library;

final RegExp _tashkeel = RegExp(r'[\u064B-\u065F\u0670\u06D6-\u06ED\u0640]');
final RegExp _notWord = RegExp(r'[^\p{L}\p{N}\s]', unicode: true);
final RegExp _spaces = RegExp(r'\s+');

const Map<String, String> _map = {
  'أ': 'ا',
  'إ': 'ا',
  'آ': 'ا',
  'ٱ': 'ا',
  'ؤ': '',
  'ئ': '',
  'ء': '',
  'ة': 'ه',
  'ى': 'ي',
  'ی': 'ي',
  'ک': 'ك',
  '٠': '0',
  '١': '1',
  '٢': '2',
  '٣': '3',
  '٤': '4',
  '٥': '5',
  '٦': '6',
  '٧': '7',
  '٨': '8',
  '٩': '9',
  '۰': '0',
  '۱': '1',
  '۲': '2',
  '۳': '3',
  '۴': '4',
  '۵': '5',
  '۶': '6',
  '۷': '7',
  '۸': '8',
  '۹': '9',
};

final RegExp _longVowels = RegExp('[اوي]');

/// Step 1 only: unify letter forms, no vowel stripping. Handy for display
/// highlighting.
String unifyArabic(String input) {
  var s = input.toLowerCase().replaceAll(_tashkeel, '');
  final b = StringBuffer();
  for (final ch in s.split('')) {
    b.write(_map[ch] ?? ch);
  }
  s = b.toString().replaceAll(_notWord, ' ');
  return s.replaceAll(_spaces, ' ').trim();
}

/// The search form: unified letters, then the consonant skeleton per word.
String normalizeArabic(String input) {
  final words = unifyArabic(input).split(' ').where((w) => w.isNotEmpty);
  return words.map((w) {
    var skeleton = w.replaceAll(_longVowels, '');
    // A final ه is dropped too, so ماله and مالو (both مال) match. Only when
    // something else is left, so a lone ه (from هو) stays.
    if (skeleton.length > 1 && skeleton.endsWith('ه')) {
      skeleton = skeleton.substring(0, skeleton.length - 1);
    }
    return skeleton.isEmpty ? w : skeleton;
  }).join(' ');
}

/// Builds an FTS5 MATCH expression from a user query: every word must match
/// as a prefix. Returns null when nothing searchable is left.
String? buildFtsQuery(String userQuery) {
  final words = normalizeArabic(userQuery).split(' ').where((w) => w.isNotEmpty);
  if (words.isEmpty) return null;
  return words.map((w) => '"$w"*').join(' ');
}
