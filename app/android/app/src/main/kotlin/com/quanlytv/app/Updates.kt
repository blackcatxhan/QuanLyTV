package com.quanlytv.app

import android.app.PendingIntent
import android.content.BroadcastReceiver
import android.content.Context
import android.content.Intent
import android.content.pm.PackageInstaller
import android.os.Build
import android.os.Handler
import android.os.Looper
import io.flutter.plugin.common.MethodChannel
import java.io.File
import kotlin.concurrent.thread

/**
 * Hands a downloaded version of this app to Android, which asks the person and refuses any APK that is not signed
 * with the key of the installed one. When it succeeds the app is closed, so only failures are ever answered.
 */
object Updates {
    private val main = Handler(Looper.getMainLooper())
    private var waiting: MethodChannel.Result? = null
    private var session = -1

    fun install(context: Context, path: String, result: MethodChannel.Result) {
        finish("aborted", null)
        waiting = result
        thread {
            try {
                val installer = context.packageManager.packageInstaller
                for (old in installer.mySessions) runCatching { installer.abandonSession(old.sessionId) }
                val params = PackageInstaller.SessionParams(PackageInstaller.SessionParams.MODE_FULL_INSTALL)
                params.setAppPackageName(context.packageName)
                val id = installer.createSession(params)
                main.post { session = id }
                installer.openSession(id).use { open ->
                    val file = File(path)
                    open.openWrite("app.apk", 0, file.length()).use { out ->
                        file.inputStream().use { it.copyTo(out, 1 shl 16) }
                        open.fsync(out)
                    }
                    // Android writes the outcome into this intent, so it has to be mutable; it names our own receiver.
                    val mutable = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.S) PendingIntent.FLAG_MUTABLE else 0
                    val back = PendingIntent.getBroadcast(
                        context, id, Intent(context, UpdateReceiver::class.java),
                        PendingIntent.FLAG_UPDATE_CURRENT or mutable
                    )
                    open.commit(back.intentSender)
                }
            } catch (e: Exception) {
                main.post { finish("failed", e.message) }
            }
        }
    }

    fun answer(context: Context, intent: Intent) {
        // An abandoned earlier attempt reports too.
        if (intent.getIntExtra(PackageInstaller.EXTRA_SESSION_ID, -1) != session) return
        val message = intent.getStringExtra(PackageInstaller.EXTRA_STATUS_MESSAGE)
        when (intent.getIntExtra(PackageInstaller.EXTRA_STATUS, PackageInstaller.STATUS_FAILURE)) {
            PackageInstaller.STATUS_PENDING_USER_ACTION -> {
                @Suppress("DEPRECATION")
                val question = intent.getParcelableExtra<Intent>(Intent.EXTRA_INTENT)
                try {
                    context.startActivity(question!!.addFlags(Intent.FLAG_ACTIVITY_NEW_TASK))
                } catch (e: Exception) {
                    finish("failed", e.message)
                }
            }
            PackageInstaller.STATUS_SUCCESS -> Unit
            PackageInstaller.STATUS_FAILURE_ABORTED -> finish("aborted", message)
            PackageInstaller.STATUS_FAILURE_CONFLICT, PackageInstaller.STATUS_FAILURE_INCOMPATIBLE ->
                finish("conflict", message)
            PackageInstaller.STATUS_FAILURE_STORAGE -> finish("storage", message)
            else -> finish("failed", message)
        }
    }

    private fun finish(code: String, message: String?) {
        waiting?.error(code, message, null)
        waiting = null
    }
}

class UpdateReceiver : BroadcastReceiver() {
    override fun onReceive(context: Context, intent: Intent) = Updates.answer(context.applicationContext, intent)
}
