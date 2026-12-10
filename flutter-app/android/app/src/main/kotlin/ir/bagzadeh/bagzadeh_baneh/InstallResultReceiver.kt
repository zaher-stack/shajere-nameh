package ir.bagzadeh.bagzadeh_baneh

import android.app.PendingIntent
import android.content.BroadcastReceiver
import android.content.Context
import android.content.Intent
import android.content.pm.PackageInstaller

class InstallResultReceiver : BroadcastReceiver() {
    override fun onReceive(context: Context, intent: Intent) {
        val status =
            intent.getIntExtra(PackageInstaller.EXTRA_STATUS, PackageInstaller.STATUS_FAILURE)
        when (status) {
            PackageInstaller.STATUS_SUCCESS -> {
                // Update applied silently -> restart the app exactly once.
                val launch =
                    context.packageManager.getLaunchIntentForPackage(context.packageName)
                if (launch != null) {
                    launch.addFlags(
                        Intent.FLAG_ACTIVITY_NEW_TASK or Intent.FLAG_ACTIVITY_CLEAR_TASK
                    )
                    val pi = PendingIntent.getActivity(
                        context,
                        1001,
                        launch,
                        PendingIntent.FLAG_UPDATE_CURRENT or PendingIntent.FLAG_IMMUTABLE
                    )
                    try {
                        pi.send()
                    } catch (_: Exception) {
                        context.startActivity(launch)
                    }
                }
            }
            PackageInstaller.STATUS_PENDING_USER_ACTION -> {
                // Rare devices demand a confirmation: surface it directly.
                val confirm = intent.getParcelableExtra<Intent>(Intent.EXTRA_INTENT)
                if (confirm != null) {
                    confirm.addFlags(
                        Intent.FLAG_ACTIVITY_NEW_TASK or
                            Intent.FLAG_ACTIVITY_EXCLUDE_FROM_RECENTS
                    )
                    try {
                        context.startActivity(confirm)
                    } catch (_: Exception) {
                        val pi = PendingIntent.getActivity(
                            context,
                            1002,
                            confirm,
                            PendingIntent.FLAG_UPDATE_CURRENT or PendingIntent.FLAG_IMMUTABLE
                        )
                        try {
                            pi.send()
                        } catch (_: Exception) {}
                    }
                }
            }
        }
    }
}
