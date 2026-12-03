package com.nadi.music_control

import android.os.Bundle
import com.ryanheise.audioservice.AudioServiceActivity
import java.io.File

class MainActivity : AudioServiceActivity() {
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
