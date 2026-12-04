import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import '../core/settings.dart';
import 'database.dart';

/// What happened when the lyrics were kept with the song file.
enum LyricsWrite {
  /// Inside the file's tag and in a .lrc next to it.
  tag,

  /// Only in a .lrc next to it: the tag was left alone or could not be changed.
  lrc,

  /// Nothing was written: the setting is off, no permission, or the file is gone.
  none,
}

/// Keeps lyrics with the song file so they travel with it: a .lrc file next to
/// the song, and for MP3 the same text inside the file's ID3 tag (a USLT
/// frame).
///
/// The tag is only ever extended, never rebuilt: the header's size field grows
/// and the new frame plus padding go after the frames that were already there,
/// so every existing byte keeps its place. A file that already carries lyrics
/// is left untouched. Everything is written to a temp file first and only then
/// renamed over the song, so a failure cannot leave a half-written file.
class LyricsFileWriter {
  LyricsFileWriter._();

  static Future<LyricsWrite> write(Song song, String plain, String? synced) async {
    if (!AppSettings.lyricsInFile.value) return LyricsWrite.none;
    final text = (synced != null && synced.trim().isNotEmpty) ? synced.trim() : plain.trim();
    if (text.isEmpty) return LyricsWrite.none;
    final lrc = await _writeSidecar(song.path, text);
    final tag = await _writeTag(song.path, text);
    if (tag) return LyricsWrite.tag;
    return lrc ? LyricsWrite.lrc : LyricsWrite.none;
  }

  /// True when the app may write next to the songs right now.
  static Future<bool> canWrite(String path) async {
    try {
      final dot = path.lastIndexOf('.');
      final base = dot > path.lastIndexOf('/') ? path.substring(0, dot) : path;
      final probe = File('$base.mcprobe');
      await probe.writeAsString('x', flush: true);
      await probe.delete();
      return true;
    } catch (_) {
      return false;
    }
  }

  static Future<bool> _writeSidecar(String path, String text) async {
    try {
      final dot = path.lastIndexOf('.');
      final base = dot > path.lastIndexOf('/') ? path.substring(0, dot) : path;
      final file = File('$base.lrc');
      final body = utf8.encode(text.endsWith('\n') ? text : '$text\n');
      if (await file.exists()) {
        final old = await file.readAsBytes();
        if (old.length == body.length) {
          var same = true;
          for (var i = 0; i < old.length; i++) {
            if (old[i] != body[i]) {
              same = false;
              break;
            }
          }
          if (same) return true;
        }
      }
      await file.writeAsBytes(body, flush: true);
      return true;
    } catch (_) {
      return false;
    }
  }

  static Future<bool> _writeTag(String path, String text) async {
    if (!path.toLowerCase().endsWith('.mp3')) return false;
    try {
      final file = File(path);
      if (!await file.exists()) return false;
      final length = await file.length();
      if (length <= 0) return false;
      var version = 3;
      var tagSize = 0;
      var audioStart = 0;
      final raf = await file.open(mode: FileMode.read);
      Uint8List head;
      try {
        head = await raf.read(10);
      } finally {
        await raf.close();
      }
      if (head.length >= 10 && head[0] == 0x49 && head[1] == 0x44 && head[2] == 0x33) {
        version = head[3];
        if (version != 3 && version != 4) return false;
        // Unsynchronised tags and tags with a footer keep their bytes as they are.
        if ((head[5] & 0x90) != 0) return false;
        tagSize = (head[6] << 21) | (head[7] << 14) | (head[8] << 7) | head[9];
        if (tagSize <= 0 || tagSize > 8 * 1024 * 1024) return false;
        audioStart = 10 + tagSize;
        if (audioStart > length) return false;
      }
      Uint8List? oldBody;
      if (tagSize > 0) {
        final body = await file.open(mode: FileMode.read);
        try {
          await body.setPosition(10);
          oldBody = await body.read(tagSize);
        } finally {
          await body.close();
        }
        if (oldBody.length != tagSize) return false;
        if (_hasLyricsFrame(oldBody, version)) return false;
      }
      final frame = _usltFrame(version, text);
      const pad = 512;
      final bodySize = tagSize + frame.length + pad;
      final header = Uint8List(10);
      header[0] = 0x49;
      header[1] = 0x44;
      header[2] = 0x33;
      header[3] = version;
      header[4] = 0;
      header[5] = 0;
      header[6] = (bodySize >> 21) & 0x7F;
      header[7] = (bodySize >> 14) & 0x7F;
      header[8] = (bodySize >> 7) & 0x7F;
      header[9] = bodySize & 0x7F;
      final tmp = File('$path.mclyrics');
      final out = await tmp.open(mode: FileMode.write);
      try {
        await out.writeFrom(header);
        if (oldBody != null) await out.writeFrom(oldBody);
        await out.writeFrom(frame);
        await out.writeFrom(Uint8List(pad));
        final src = await file.open(mode: FileMode.read);
        try {
          await src.setPosition(audioStart);
          while (true) {
            final chunk = await src.read(1 << 20);
            if (chunk.isEmpty) break;
            await out.writeFrom(chunk);
          }
        } finally {
          await src.close();
        }
        await out.flush();
      } finally {
        await out.close();
      }
      try {
        await tmp.rename(path);
        return true;
      } catch (_) {
        try {
          await tmp.delete();
        } catch (_) {}
        return false;
      }
    } catch (_) {
      return false;
    }
  }

  static bool _hasLyricsFrame(Uint8List data, int version) {
    var pos = 0;
    while (pos + 10 <= data.length) {
      if (data[pos] == 0) break;
      final id = String.fromCharCodes(data.sublist(pos, pos + 4));
      final size = version == 4
          ? (data[pos + 4] << 21) |
              (data[pos + 5] << 14) |
              (data[pos + 6] << 7) |
              data[pos + 7]
          : (data[pos + 4] << 24) |
              (data[pos + 5] << 16) |
              (data[pos + 6] << 8) |
              data[pos + 7];
      if (id == 'USLT' || id == 'SYLT') return true;
      if (size <= 0) break;
      pos += 10 + size;
    }
    return false;
  }

  static Uint8List _usltFrame(int version, String text) {
    final b = BytesBuilder();
    b.addByte(1); // UTF-16 with a byte order mark
    b.add(<int>[0x65, 0x6E, 0x67]); // 'eng'
    b.add(<int>[0xFF, 0xFE, 0x00, 0x00]); // empty content descriptor
    b.add(<int>[0xFF, 0xFE]); // the lyrics, little endian
    for (final unit in text.codeUnits) {
      b.addByte(unit & 0xFF);
      b.addByte((unit >> 8) & 0xFF);
    }
    final data = b.takeBytes();
    final out = Uint8List(10 + data.length);
    out[0] = 0x55; // U
    out[1] = 0x53; // S
    out[2] = 0x4C; // L
    out[3] = 0x54; // T
    final n = data.length;
    if (version == 4) {
      out[4] = (n >> 21) & 0x7F;
      out[5] = (n >> 14) & 0x7F;
      out[6] = (n >> 7) & 0x7F;
      out[7] = n & 0x7F;
    } else {
      out[4] = (n >> 24) & 0xFF;
      out[5] = (n >> 16) & 0xFF;
      out[6] = (n >> 8) & 0xFF;
      out[7] = n & 0xFF;
    }
    out[8] = 0;
    out[9] = 0;
    out.setRange(10, 10 + n, data);
    return out;
  }
}
