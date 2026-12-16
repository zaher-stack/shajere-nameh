package ir.bagzadeh.bagzadeh_baneh

import android.app.PendingIntent
import android.content.Intent
import android.content.pm.PackageInstaller
import androidx.core.content.FileProvider
import io.flutter.embedding.android.FlutterFragmentActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel
import java.io.File

class MainActivity : FlutterFragmentActivity() {
    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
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
