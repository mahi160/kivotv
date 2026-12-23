package com.kivo.tv

import android.app.PendingIntent
import android.content.ActivityNotFoundException
import android.content.Intent
import android.content.pm.PackageInstaller
import android.os.Build
import android.os.storage.StorageManager
import android.os.Bundle
import android.util.Log
import android.view.WindowManager
import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel
import java.io.File
import java.io.IOException
import java.util.UUID
import java.util.concurrent.Executors

class MainActivity : FlutterActivity() {
    companion object {
        private const val TAG = "KivoUpdater"
        private const val ACTION_INSTALL_STATUS = "com.kivo.tv.INSTALL_STATUS"
        private const val EXTRA_TOKEN = "com.kivo.tv.INSTALL_TOKEN"
        private const val PENDING_TOKEN = "token"
        private const val CONFIRMATION_SHOWN = "confirmation_shown"
    }

    private val installWorker = Executors.newSingleThreadExecutor()

    // The Flutter call waiting for the installer's verdict. UI thread only.
    private var waiting: MethodChannel.Result? = null

    // The install in flight. Stored so a recreated activity still knows it.
    private val pendingInstall by lazy { getSharedPreferences("install", MODE_PRIVATE) }

    // Self-update bridge for lib/services/app_updater.dart.
    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, "kivo/updater")
            .setMethodCallHandler { call, result ->
                when (call.method) {
                    "abi" -> result.success(Build.SUPPORTED_ABIS.firstOrNull())
                    "cacheDir" -> result.success(cacheDir.absolutePath)
                    "install" -> {
                        val path = call.argument<String>("path")
                        if (path == null) {
                            result.error("args", "path required", null)
                        } else {
                            install(File(path), result)
                        }
                    }
                    else -> result.notImplemented()
                }
            }
    }

    private fun install(apk: File, result: MethodChannel.Result) {
        // A newer request replaces one that never got an answer.
        waiting?.error("cancelled", null, null)
        waiting = result
        val token = UUID.randomUUID().toString()
        pendingInstall.edit().putString(PENDING_TOKEN, token).remove(CONFIRMATION_SHOWN).apply()
        // Copying and syncing the whole APK must not block the UI thread.
        installWorker.execute {
            try {
                commitSession(apk, token)
            } catch (e: Exception) {
                Log.w(TAG, "Install session failed", e)
                val full = e is IOException && lacksSpaceFor(apk.length())
                runOnUiThread { endInstall(token, if (full) "storage" else "failed") }
            }
        }
    }

    // usableSpace counts blocks Android holds back, so from O ask what it would
    // really hand out.
    private fun lacksSpaceFor(bytes: Long): Boolean {
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) {
            try {
                val storage = getSystemService(StorageManager::class.java)
                return storage.getAllocatableBytes(storage.getUuidForPath(filesDir)) < bytes
            } catch (e: IOException) {
                Log.w(TAG, "Couldn't read allocatable space", e)
            }
        }
        return filesDir.usableSpace < bytes
    }

    // PackageInstaller session: no FileProvider needed. The system answers
    // through [handleInstallStatus].
    private fun commitSession(apk: File, token: String) {
        val installer = packageManager.packageInstaller
        val sessionId = installer.createSession(
            PackageInstaller.SessionParams(PackageInstaller.SessionParams.MODE_FULL_INSTALL)
        )
        var committed = false
        try {
            installer.openSession(sessionId).use { session ->
                apk.inputStream().use { input ->
                    session.openWrite("kivo.apk", 0, apk.length()).use { out ->
                        input.copyTo(out)
                        session.fsync(out)
                    }
                }
                // Mutable: the installer fills in EXTRA_STATUS / EXTRA_INTENT.
                val flags = PendingIntent.FLAG_UPDATE_CURRENT or
                    if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.S) PendingIntent.FLAG_MUTABLE else 0
                val callback = PendingIntent.getActivity(
                    this,
                    sessionId,
                    Intent(this, MainActivity::class.java)
                        .setAction(ACTION_INSTALL_STATUS)
                        // The installer's screen may still be on top; without
                        // these, the answer opens a second copy of the app that
                        // knows nothing about the waiting call.
                        .addFlags(Intent.FLAG_ACTIVITY_CLEAR_TOP or Intent.FLAG_ACTIVITY_SINGLE_TOP)
                        .putExtra(EXTRA_TOKEN, token),
                    flags,
                )
                session.commit(callback.intentSender)
                committed = true
            }
        } finally {
            if (!committed) runCatching { installer.abandonSession(sessionId) }
        }
    }

    private fun endInstall(token: String, error: String?) {
        if (pendingInstall.getString(PENDING_TOKEN, null) != token) return
        pendingInstall.edit().clear().apply()
        val result = waiting ?: return
        waiting = null
        if (error == null) result.success(null) else result.error(error, null, null)
    }

    private fun handleInstallStatus(intent: Intent) {
        if (intent.action != ACTION_INSTALL_STATUS) return
        // This activity is exported: act only on the callback for an install we
        // started, never on an intent another app made up.
        val token = pendingInstall.getString(PENDING_TOKEN, null) ?: return
        if (intent.getStringExtra(EXTRA_TOKEN) != token) return
        when (intent.getIntExtra(PackageInstaller.EXTRA_STATUS, PackageInstaller.STATUS_FAILURE)) {
            PackageInstaller.STATUS_PENDING_USER_ACTION -> confirmInstall(intent, token)
            PackageInstaller.STATUS_SUCCESS -> endInstall(token, null)
            PackageInstaller.STATUS_FAILURE_ABORTED -> endInstall(token, "cancelled")
            PackageInstaller.STATUS_FAILURE_STORAGE -> endInstall(token, "storage")
            else -> endInstall(token, "failed")
        }
    }

    private fun confirmInstall(intent: Intent, token: String) {
        // A recreated activity receives the same intent again.
        if (pendingInstall.getBoolean(CONFIRMATION_SHOWN, false)) return
        pendingInstall.edit().putBoolean(CONFIRMATION_SHOWN, true).apply()
        val confirm = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.TIRAMISU) {
            intent.getParcelableExtra(Intent.EXTRA_INTENT, Intent::class.java)
        } else {
            @Suppress("DEPRECATION")
            intent.getParcelableExtra(Intent.EXTRA_INTENT)
        }
        if (confirm == null) return endInstall(token, "failed")
        try {
            startActivity(confirm)
        } catch (e: ActivityNotFoundException) {
            Log.w(TAG, "No installer confirmation screen", e)
            endInstall(token, "failed")
        }
    }

    override fun onNewIntent(intent: Intent) {
        super.onNewIntent(intent)
        handleInstallStatus(intent)
    }

    override fun onDestroy() {
        installWorker.shutdown()
        super.onDestroy()
    }

    override fun onCreate(savedInstanceState: Bundle?) {
        super.onCreate(savedInstanceState)

        // SOFT_INPUT_STATE_HIDDEN: hides the keyboard when the activity
        // opens (so Home / Player don’t show a keyboard on launch) but
        // allows it to appear when a text field gains focus (needed for
        // the Search screen on Android TV).
        // SOFT_INPUT_ADJUST_NOTHING: don’t resize / pan the window —
        // the search field is already at the top so scrolling is fine.
        window.setSoftInputMode(
            WindowManager.LayoutParams.SOFT_INPUT_STATE_HIDDEN or
            WindowManager.LayoutParams.SOFT_INPUT_ADJUST_NOTHING
        )

        handleInstallStatus(intent)
    }
}
