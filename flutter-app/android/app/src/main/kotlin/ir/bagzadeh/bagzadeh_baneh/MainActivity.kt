package ir.bagzadeh.bagzadeh_baneh

import android.app.PendingIntent
import android.content.Context
import android.content.Intent
import android.content.pm.PackageInstaller
import android.media.AudioAttributes
import android.media.AudioManager
import android.media.MediaPlayer
import android.media.RingtoneManager
import android.os.Build
import android.os.Bundle
import android.os.VibrationEffect
import android.os.Vibrator
import android.os.VibratorManager
import android.view.WindowInsets
import android.view.WindowInsetsAnimation
import androidx.core.content.FileProvider
import io.flutter.embedding.android.FlutterFragmentActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel
import java.io.File

class MainActivity : FlutterFragmentActivity() {
    private var ringPlayer: MediaPlayer? = null
    private var vibrator: Vibrator? = null

    override fun onCreate(savedInstanceState: Bundle?) {
        super.onCreate(savedInstanceState)
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.R) {
            val decor = window.decorView
            decor.setWindowInsetsAnimationCallback(
                object : WindowInsetsAnimation.Callback(DISPATCH_MODE_CONTINUE_ON_SUBTREE) {
                    override fun onProgress(
                        insets: WindowInsets,
                        runningAnimations: MutableList<WindowInsetsAnimation>,
                    ): WindowInsets = insets

                    override fun onEnd(animation: WindowInsetsAnimation) {
                        if (animation.typeMask and WindowInsets.Type.ime() != 0) {
                            // Refresh settled insets in the same frame after Flutter's
                            // ImeSyncDeferringInsetsCallback finishes (fixes #191156/#197777).
                            decor.requestApplyInsets()
                        }
                    }
                }
            )
        }
    }

    override fun onPostResume() {
        super.onPostResume()
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.R) {
            window.decorView.post { window.decorView.requestApplyInsets() }
        }
    }

    private fun startNativeRingtone() {
        stopNativeRingtone()
        try {
            val am = getSystemService(Context.AUDIO_SERVICE) as? AudioManager
            val mode = am?.ringerMode ?: AudioManager.RINGER_MODE_NORMAL
            if (mode == AudioManager.RINGER_MODE_SILENT) return

            // Vibrate in both NORMAL and VIBRATE modes
            try {
                val vib = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.S) {
                    (getSystemService(Context.VIBRATOR_MANAGER_SERVICE) as? VibratorManager)?.defaultVibrator
                } else {
                    @Suppress("DEPRECATION")
                    getSystemService(Context.VIBRATOR_SERVICE) as? Vibrator
                }
                vibrator = vib
                val pattern = longArrayOf(0L, 800L, 1000L, 800L, 1000L)
                if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) {
                    vib?.vibrate(VibrationEffect.createWaveform(pattern, 0))
                } else {
                    @Suppress("DEPRECATION")
                    vib?.vibrate(pattern, 0)
                }
            } catch (_: Exception) {}

            if (mode != AudioManager.RINGER_MODE_NORMAL) return

            val uri = RingtoneManager.getDefaultUri(RingtoneManager.TYPE_RINGTONE)
                ?: RingtoneManager.getDefaultUri(RingtoneManager.TYPE_ALARM)
                ?: RingtoneManager.getDefaultUri(RingtoneManager.TYPE_NOTIFICATION)
                ?: return
            val mp = MediaPlayer().apply {
                setAudioAttributes(
                    AudioAttributes.Builder()
                        .setUsage(AudioAttributes.USAGE_NOTIFICATION_RINGTONE)
                        .setContentType(AudioAttributes.CONTENT_TYPE_SONIFICATION)
                        .build()
                )
                setDataSource(this@MainActivity, uri)
                isLooping = true
                prepare()
                start()
            }
            ringPlayer = mp
        } catch (_: Exception) {
            stopNativeRingtone()
        }
    }

    private fun stopNativeRingtone() {
        try {
            ringPlayer?.let {
                if (it.isPlaying) it.stop()
                it.reset()
                it.release()
            }
        } catch (_: Exception) {}
        ringPlayer = null
        try {
            vibrator?.cancel()
        } catch (_: Exception) {}
        vibrator = null
    }

    override fun onDestroy() {
        stopNativeRingtone()
        super.onDestroy()
    }

    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, "bagzadeh/ringtone")
            .setMethodCallHandler { call, result ->
                when (call.method) {
                    "start" -> {
                        startNativeRingtone()
                        result.success(true)
                    }
                    "stop" -> {
                        stopNativeRingtone()
                        result.success(true)
                    }
                    else -> result.notImplemented()
                }
            }
        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, "bagzadeh/install")
            .setMethodCallHandler { call, result ->
                when (call.method) {
                    "getVersionName" -> {
                        try {
                            @Suppress("DEPRECATION")
                            val versionName = packageManager.getPackageInfo(packageName, 0).versionName
                            result.success(versionName ?: "")
                        } catch (e: Exception) {
                            result.success("")
                        }
                    }
                    "getApkPath" -> {
                        result.success(applicationInfo.sourceDir)
                    }
                    "getInstaller" -> {
                        try {
                            result.success(
                                packageManager.getInstallerPackageName(packageName) ?: ""
                            )
                        } catch (e: Exception) {
                            result.success("")
                        }
                    }
                    "installApk" -> {
                        val path = call.argument<String>("path") ?: ""
                        // Silent self-update: PackageInstaller session installs
                        // in the background WITHOUT any dialog and the
                        // InstallResultReceiver restarts the app once.
                        try {
                            val file = File(path)
                            val installer = packageManager.packageInstaller
                            val params = PackageInstaller.SessionParams(
                                PackageInstaller.SessionParams.MODE_FULL_INSTALL
                            )
                            val sessionId = installer.createSession(params)
                            val session = installer.openSession(sessionId)
                            session.openWrite("app.apk", 0L, file.length()).use { out ->
                                file.inputStream().use { input -> input.copyTo(out) }
                                session.fsync(out)
                            }
                            val i2 = Intent(this, InstallResultReceiver::class.java)
                            val pending = PendingIntent.getBroadcast(
                                this,
                                sessionId,
                                i2,
                                PendingIntent.FLAG_UPDATE_CURRENT or PendingIntent.FLAG_MUTABLE
                            )
                            session.commit(pending.intentSender)
                            session.close()
                            result.success(true)
                        } catch (e: Exception) {
                            // Last resort: classic installer dialog
                            try {
                                val file = File(path)
                                val uri = FileProvider.getUriForFile(
                                    this, "$packageName.fileprovider", file
                                )
                                val intent = Intent(Intent.ACTION_VIEW).apply {
                                    setDataAndType(
                                        uri,
                                        "application/vnd.android.package-archive"
                                    )
                                    addFlags(
                                        Intent.FLAG_GRANT_READ_URI_PERMISSION or
                                            Intent.FLAG_ACTIVITY_NEW_TASK or
                                            Intent.FLAG_ACTIVITY_EXCLUDE_FROM_RECENTS
                                    )
                                }
                                startActivity(intent)
                                result.success(true)
                            } catch (e2: Exception) {
                                result.error("ERR", e2.message, null)
                            }
                        }
                    }
                    else -> result.notImplemented()
                }
            }
    }
}
