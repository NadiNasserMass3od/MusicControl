package com.nadi.music_control

import android.content.Intent
import android.net.Uri
import android.os.Bundle
import android.provider.Settings
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel
import com.ryanheise.audioservice.AudioServiceActivity
import java.io.File

class MainActivity : AudioServiceActivity() {
    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, "music_control/audio_tools")
            .setMethodCallHandler { call, result ->
                when (call.method) {
                    "canWrite" -> result.success(Settings.System.canWrite(this))
                    "openWriteSettings" -> {
                        val i = Intent(Settings.ACTION_MANAGE_WRITE_SETTINGS, Uri.parse("package:" + packageName))
                        i.addFlags(Intent.FLAG_ACTIVITY_NEW_TASK)
                        startActivity(i)
                        result.success(true)
                    }
                    "waveform" -> work(result) {
                        AudioTools.waveform(call.argument<String>("path")!!, call.argument<Int>("bars")!!)
                    }
                    "trim" -> work(result) {
                        AudioTools.trim(
                            this,
                            call.argument<String>("path")!!,
                            (call.argument<Number>("startMs")!!).toLong(),
                            (call.argument<Number>("endMs")!!).toLong(),
                            call.argument<String>("name")!!,
                            call.argument<String>("kind")!!,
                        )
                    }
                    "volumePanel" -> {
                        try {
                            val am = getSystemService(AUDIO_SERVICE) as android.media.AudioManager
                            am.adjustStreamVolume(
                                android.media.AudioManager.STREAM_MUSIC,
                                android.media.AudioManager.ADJUST_SAME,
                                android.media.AudioManager.FLAG_SHOW_UI,
                            )
                            result.success(true)
                        } catch (t: Throwable) {
                            result.error("audio_tools", t.toString(), null)
                        }
                    }
                    "shareSongs" -> {
                        try {
                            val ids = call.argument<List<Number>>("ids") ?: emptyList()
                            val uris = ArrayList<Uri>()
                            for (n in ids) {
                                uris.add(android.content.ContentUris.withAppendedId(
                                    android.provider.MediaStore.Audio.Media.EXTERNAL_CONTENT_URI,
                                    n.toLong()))
                            }
                            val send = Intent(Intent.ACTION_SEND_MULTIPLE)
                            send.type = "audio/*"
                            send.putParcelableArrayListExtra(Intent.EXTRA_STREAM, uris)
                            send.addFlags(Intent.FLAG_GRANT_READ_URI_PERMISSION)
                            val chooser = Intent.createChooser(send, null)
                            chooser.addFlags(Intent.FLAG_ACTIVITY_NEW_TASK)
                            startActivity(chooser)
                            result.success(true)
                        } catch (t: Throwable) {
                            result.error("audio_tools", t.toString(), null)
                        }
                    }
                    "setDefault" -> work(result) {
                        AudioTools.setDefault(this, call.argument<String>("uri")!!, call.argument<String>("kind")!!)
                        true
                    }
                    else -> result.notImplemented()
                }
            }
    }

    private fun work(result: MethodChannel.Result, block: () -> Any?) {
        Thread {
            try {
                val v = block()
                runOnUiThread { result.success(v) }
            } catch (t: Throwable) {
                runOnUiThread { result.error("audio_tools", t.toString(), null) }
            }
        }.start()
    }

    override fun onCreate(savedInstanceState: Bundle?) {
        installCrashLogger()
        super.onCreate(savedInstanceState)
    }

    // Native/Java crashes never reach Dart. Save the stack to a file; the app
    // shows it on the next launch.
    private fun installCrashLogger() {
        val dir = filesDir
        val previous = Thread.getDefaultUncaughtExceptionHandler()
        Thread.setDefaultUncaughtExceptionHandler { thread, error ->
            try {
                File(dir, "last_crash.txt").writeText(
                    "thread=" + thread.name + "\n" + android.util.Log.getStackTraceString(error)
                )
            } catch (_: Throwable) {
            }
            previous?.uncaughtException(thread, error)
        }
    }
}
