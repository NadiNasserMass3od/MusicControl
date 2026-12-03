package com.nadi.music_control

import android.content.ContentValues
import android.content.Context
import android.media.MediaCodec
import android.media.MediaCodecInfo
import android.media.MediaExtractor
import android.media.MediaFormat
import android.media.MediaMuxer
import android.media.RingtoneManager
import android.net.Uri
import android.os.Build
import android.os.Environment
import android.provider.MediaStore
import java.io.File
import java.nio.ByteBuffer
import java.nio.ByteOrder

object AudioTools {
    private const val TIMEOUT_US = 10000L

    /** Decodes [path] between the two times and hands every PCM chunk to [sink]. */
    private fun decode(
        path: String,
        startUs: Long,
        endUs: Long,
        sink: (ByteBuffer, Int, Long, Int, Int) -> Unit,
    ) {
        val extractor = MediaExtractor()
        var codec: MediaCodec? = null
        try {
            extractor.setDataSource(path)
            var track = -1
            var mime = ""
            for (i in 0 until extractor.trackCount) {
                val m = extractor.getTrackFormat(i).getString(MediaFormat.KEY_MIME) ?: ""
                if (m.startsWith("audio/")) {
                    track = i
                    mime = m
                    break
                }
            }
            if (track < 0) throw IllegalStateException("no audio track")
            extractor.selectTrack(track)
            val format = extractor.getTrackFormat(track)
            var sampleRate = format.getInteger(MediaFormat.KEY_SAMPLE_RATE)
            var channels = format.getInteger(MediaFormat.KEY_CHANNEL_COUNT)
            codec = MediaCodec.createDecoderByType(mime)
            codec.configure(format, null, null, 0)
            codec.start()
            if (startUs > 0) extractor.seekTo(startUs, MediaExtractor.SEEK_TO_PREVIOUS_SYNC)
            val info = MediaCodec.BufferInfo()
            var inputDone = false
            var outputDone = false
            while (!outputDone) {
                if (!inputDone) {
                    val idx = codec.dequeueInputBuffer(TIMEOUT_US)
                    if (idx >= 0) {
                        val ib = codec.getInputBuffer(idx)!!
                        val size = extractor.readSampleData(ib, 0)
                        if (size < 0 || extractor.sampleTime > endUs) {
                            codec.queueInputBuffer(idx, 0, 0, 0, MediaCodec.BUFFER_FLAG_END_OF_STREAM)
                            inputDone = true
                        } else {
                            codec.queueInputBuffer(idx, 0, size, extractor.sampleTime, 0)
                            extractor.advance()
                        }
                    }
                }
                val oidx = codec.dequeueOutputBuffer(info, TIMEOUT_US)
                if (oidx >= 0) {
                    if (info.size > 0 && info.presentationTimeUs >= startUs && info.presentationTimeUs < endUs) {
                        val ob = codec.getOutputBuffer(oidx)!!
                        ob.position(info.offset)
                        ob.limit(info.offset + info.size)
                        sink(ob, info.size, info.presentationTimeUs, sampleRate, channels)
                    }
                    codec.releaseOutputBuffer(oidx, false)
                    if ((info.flags and MediaCodec.BUFFER_FLAG_END_OF_STREAM) != 0) outputDone = true
                } else if (oidx == MediaCodec.INFO_OUTPUT_FORMAT_CHANGED) {
                    val nf = codec.outputFormat
                    sampleRate = nf.getInteger(MediaFormat.KEY_SAMPLE_RATE)
                    channels = nf.getInteger(MediaFormat.KEY_CHANNEL_COUNT)
                }
            }
        } finally {
            try {
                codec?.stop()
            } catch (_: Throwable) {
            }
            try {
                codec?.release()
            } catch (_: Throwable) {
            }
            extractor.release()
        }
    }

    fun durationUs(path: String): Long {
        val ex = MediaExtractor()
        try {
            ex.setDataSource(path)
            for (i in 0 until ex.trackCount) {
                val f = ex.getTrackFormat(i)
                if ((f.getString(MediaFormat.KEY_MIME) ?: "").startsWith("audio/") &&
                    f.containsKey(MediaFormat.KEY_DURATION)
                ) {
                    return f.getLong(MediaFormat.KEY_DURATION)
                }
            }
        } finally {
            ex.release()
        }
        return 0L
    }

    /** Loudness of [bars] equal slices of the file, each between 0 and 1. */
    fun waveform(path: String, bars: Int): List<Double> {
        val total = durationUs(path)
        if (total <= 0L) throw IllegalStateException("unknown duration")
        val peaks = DoubleArray(bars)
        decode(path, 0L, Long.MAX_VALUE) { buf, _, pts, _, _ ->
            val shorts = buf.order(ByteOrder.LITTLE_ENDIAN).asShortBuffer()
            var slot = (pts * bars / total).toInt()
            if (slot >= bars) slot = bars - 1
            if (slot < 0) slot = 0
            var peak = peaks[slot]
            var i = 0
            val n = shorts.remaining()
            while (i < n) {
                val v = Math.abs(shorts.get(i).toInt()) / 32768.0
                if (v > peak) peak = v
                i += 4
            }
            peaks[slot] = peak
        }
        var max = 0.0
        for (p in peaks) if (p > max) max = p
        if (max <= 0.0) max = 1.0
        return peaks.map { it / max }
    }

    private class AacWriter(private val outPath: String) {
        private var codec: MediaCodec? = null
        private var muxer: MediaMuxer? = null
        private var track = -1
        private var started = false
        private var rate = 44100
        private var chans = 2
        private var samples = 0L
        private val info = MediaCodec.BufferInfo()

        fun open(sampleRate: Int, channels: Int) {
            rate = sampleRate
            chans = channels
            val f = MediaFormat.createAudioFormat(MediaFormat.MIMETYPE_AUDIO_AAC, sampleRate, channels)
            f.setInteger(MediaFormat.KEY_AAC_PROFILE, MediaCodecInfo.CodecProfileLevel.AACObjectLC)
            f.setInteger(MediaFormat.KEY_BIT_RATE, 160000)
            f.setInteger(MediaFormat.KEY_MAX_INPUT_SIZE, 16384)
            val c = MediaCodec.createEncoderByType(MediaFormat.MIMETYPE_AUDIO_AAC)
            c.configure(f, null, null, MediaCodec.CONFIGURE_FLAG_ENCODE)
            c.start()
            codec = c
            muxer = MediaMuxer(outPath, MediaMuxer.OutputFormat.MUXER_OUTPUT_MPEG_4)
        }

        val isOpen: Boolean get() = codec != null

        fun feed(data: ByteArray, len: Int) {
            val c = codec!!
            val frame = 2 * chans
            var off = 0
            while (off < len) {
                val idx = c.dequeueInputBuffer(TIMEOUT_US)
                if (idx >= 0) {
                    val ib = c.getInputBuffer(idx)!!
                    ib.clear()
                    var n = Math.min(ib.remaining(), len - off)
                    n -= n % frame
                    if (n <= 0) n = Math.min(len - off, frame)
                    ib.put(data, off, n)
                    c.queueInputBuffer(idx, 0, n, samples * 1000000L / rate, 0)
                    samples += (n / frame).toLong()
                    off += n
                }
                drain(false)
            }
        }

        private fun drain(end: Boolean) {
            val c = codec!!
            while (true) {
                val idx = c.dequeueOutputBuffer(info, if (end) TIMEOUT_US else 0L)
                if (idx == MediaCodec.INFO_TRY_AGAIN_LATER) {
                    if (end) continue else return
                } else if (idx == MediaCodec.INFO_OUTPUT_FORMAT_CHANGED) {
                    track = muxer!!.addTrack(c.outputFormat)
                    muxer!!.start()
                    started = true
                } else if (idx >= 0) {
                    val ob = c.getOutputBuffer(idx)!!
                    if ((info.flags and MediaCodec.BUFFER_FLAG_CODEC_CONFIG) != 0) info.size = 0
                    if (info.size > 0 && started) {
                        ob.position(info.offset)
                        ob.limit(info.offset + info.size)
                        muxer!!.writeSampleData(track, ob, info)
                    }
                    c.releaseOutputBuffer(idx, false)
                    if ((info.flags and MediaCodec.BUFFER_FLAG_END_OF_STREAM) != 0) return
                }
            }
        }

        fun finish() {
            val c = codec ?: return
            var sent = false
            while (!sent) {
                val idx = c.dequeueInputBuffer(TIMEOUT_US)
                if (idx >= 0) {
                    c.queueInputBuffer(idx, 0, 0, samples * 1000000L / rate, MediaCodec.BUFFER_FLAG_END_OF_STREAM)
                    sent = true
                }
            }
            drain(true)
            close()
        }

        fun close() {
            try {
                codec?.stop()
            } catch (_: Throwable) {
            }
            try {
                codec?.release()
            } catch (_: Throwable) {
            }
            try {
                if (started) muxer?.stop()
            } catch (_: Throwable) {
            }
            try {
                muxer?.release()
            } catch (_: Throwable) {
            }
            codec = null
        }
    }

    private fun folderFor(kind: String): String = when (kind) {
        "alarm" -> Environment.DIRECTORY_ALARMS
        "notification" -> Environment.DIRECTORY_NOTIFICATIONS
        else -> Environment.DIRECTORY_RINGTONES
    }

    /** Cuts the clip, saves it as an .m4a in the matching system folder and returns its uri. */
    fun trim(ctx: Context, path: String, startMs: Long, endMs: Long, name: String, kind: String): String {
        val tmp = File(ctx.cacheDir, "clip_" + System.currentTimeMillis() + ".m4a")
        val writer = AacWriter(tmp.absolutePath)
        try {
            decode(path, startMs * 1000L, endMs * 1000L) { buf, size, _, rate, ch ->
                if (!writer.isOpen) writer.open(rate, ch)
                val bytes = ByteArray(size)
                buf.get(bytes)
                writer.feed(bytes, size)
            }
            if (!writer.isOpen) throw IllegalStateException("empty clip")
            writer.finish()
        } catch (t: Throwable) {
            writer.close()
            tmp.delete()
            throw t
        }
        val safe = name.replace(Regex("[\\\\/:*?\"<>|]"), "_").trim().ifEmpty { "clip" }
        val values = ContentValues()
        values.put(MediaStore.MediaColumns.DISPLAY_NAME, "$safe.m4a")
        values.put(MediaStore.MediaColumns.MIME_TYPE, "audio/mp4")
        values.put(MediaStore.Audio.Media.TITLE, safe)
        values.put(MediaStore.Audio.Media.IS_RINGTONE, kind == "ringtone")
        values.put(MediaStore.Audio.Media.IS_ALARM, kind == "alarm")
        values.put(MediaStore.Audio.Media.IS_NOTIFICATION, kind == "notification")
        values.put(MediaStore.Audio.Media.IS_MUSIC, false)
        val outUri: Uri
        if (Build.VERSION.SDK_INT >= 29) {
            values.put(MediaStore.MediaColumns.RELATIVE_PATH, folderFor(kind))
            outUri = ctx.contentResolver.insert(MediaStore.Audio.Media.EXTERNAL_CONTENT_URI, values)
                ?: throw IllegalStateException("could not create the file")
            ctx.contentResolver.openOutputStream(outUri)!!.use { out ->
                tmp.inputStream().use { it.copyTo(out) }
            }
        } else {
            @Suppress("DEPRECATION")
            val dir = Environment.getExternalStoragePublicDirectory(folderFor(kind))
            dir.mkdirs()
            val dest = File(dir, "$safe.m4a")
            tmp.copyTo(dest, true)
            @Suppress("DEPRECATION")
            values.put(MediaStore.MediaColumns.DATA, dest.absolutePath)
            outUri = ctx.contentResolver.insert(MediaStore.Audio.Media.EXTERNAL_CONTENT_URI, values)
                ?: throw IllegalStateException("could not create the file")
        }
        tmp.delete()
        return outUri.toString()
    }

    fun setDefault(ctx: Context, uri: String, kind: String) {
        val type = when (kind) {
            "alarm" -> RingtoneManager.TYPE_ALARM
            "notification" -> RingtoneManager.TYPE_NOTIFICATION
            else -> RingtoneManager.TYPE_RINGTONE
        }
        RingtoneManager.setActualDefaultRingtoneUri(ctx, type, Uri.parse(uri))
    }
}
