package com.zhanbu.lingqianji

import android.app.NotificationChannel
import android.app.NotificationManager
import android.app.PendingIntent
import android.content.ActivityNotFoundException
import android.content.Intent
import android.content.pm.PackageManager
import android.net.Uri
import android.os.Build
import android.provider.Settings
import androidx.core.app.NotificationCompat
import androidx.core.content.FileProvider
import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel
import java.io.File

/**
 * 应用内更新需要的原生能力，以及本机备份目录的通道。
 */
class MainActivity : FlutterActivity() {
    private var localBackupStore: LocalBackupStore? = null

    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        val messenger = flutterEngine.dartExecutor.binaryMessenger

        MethodChannel(messenger, "com.zhanbu.lingqianji/update")
            .setMethodCallHandler { call, result ->
                try {
                    when (call.method) {
                        "canInstall" -> result.success(canInstall())
                        "install" -> result.success(install(call.argument<String>("path")))
                        "openInstallSettings" -> {
                            openInstallSettings()
                            result.success(null)
                        }
                        "canNotify" -> result.success(canNotify())
                        "requestNotification" -> {
                            requestNotifyPermission()
                            result.success(null)
                        }
                        "notifyDownloaded" -> {
                            notifyDownloaded(
                                call.argument<String>("version"),
                                call.argument<String>("path"),
                            )
                            result.success(null)
                        }
                        else -> result.notImplemented()
                    }
                } catch (e: Exception) {
                    result.error("update_failed", e.message, null)
                }
            }

        val backup = LocalBackupStore(this)
        localBackupStore = backup
        MethodChannel(messenger, "com.zhanbu.lingqianji/local_backup")
            .setMethodCallHandler(backup)
    }

    override fun onRequestPermissionsResult(
        requestCode: Int,
        permissions: Array<out String>,
        grantResults: IntArray,
    ) {
        super.onRequestPermissionsResult(requestCode, permissions, grantResults)
        localBackupStore?.onPermissionResult(requestCode)
    }

    @Deprecated("FlutterActivity 仍通过这个回调交付文件夹授权结果")
    override fun onActivityResult(requestCode: Int, resultCode: Int, data: Intent?) {
        super.onActivityResult(requestCode, resultCode, data)
        localBackupStore?.onFolderResult(resultCode, data)
    }

    private fun canInstall(): Boolean {
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) {
            return packageManager.canRequestPackageInstalls()
        }
        return true
    }

    private fun install(path: String?): String {
        if (path == null) return "failed"
        val file = File(path)
        if (!file.exists()) return "failed"
        if (!canInstall()) return "no_permission"
        return try {
            val uri: Uri = FileProvider.getUriForFile(
                this,
                "$packageName.fileprovider",
                file,
            )
            val intent = Intent(Intent.ACTION_VIEW)
            intent.setDataAndType(uri, "application/vnd.android.package-archive")
            intent.addFlags(Intent.FLAG_GRANT_READ_URI_PERMISSION)
            startActivity(intent)
            "ok"
        } catch (e: ActivityNotFoundException) {
            "no_handler"
        } catch (e: Exception) {
            "failed"
        }
    }

    private fun openInstallSettings() {
        val intent = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) {
            Intent(
                Settings.ACTION_MANAGE_UNKNOWN_APP_SOURCES,
                Uri.parse("package:$packageName"),
            )
        } else {
            Intent(Settings.ACTION_SECURITY_SETTINGS)
        }
        try {
            startActivity(intent)
        } catch (e: ActivityNotFoundException) {
            startActivity(
                Intent(
                    Settings.ACTION_APPLICATION_DETAILS_SETTINGS,
                    Uri.parse("package:$packageName"),
                ),
            )
        }
    }

    private fun canNotify(): Boolean {
        if (Build.VERSION.SDK_INT >= 33) {
            return checkSelfPermission(android.Manifest.permission.POST_NOTIFICATIONS) ==
                PackageManager.PERMISSION_GRANTED
        }
        return true
    }

    private fun requestNotifyPermission() {
        if (Build.VERSION.SDK_INT >= 33 && !canNotify()) {
            requestPermissions(
                arrayOf(android.Manifest.permission.POST_NOTIFICATIONS),
                REQUEST_POST_NOTIFICATIONS,
            )
        }
    }

    private fun notifyDownloaded(version: String?, path: String?) {
        if (!canNotify()) return
        val manager = getSystemService(NOTIFICATION_SERVICE) as? NotificationManager ?: return
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) {
            manager.createNotificationChannel(
                NotificationChannel(
                    NOTIFICATION_CHANNEL_ID,
                    "应用更新",
                    NotificationManager.IMPORTANCE_DEFAULT,
                ),
            )
        }
        val open = Intent(this, MainActivity::class.java)
        open.flags = Intent.FLAG_ACTIVITY_SINGLE_TOP or Intent.FLAG_ACTIVITY_CLEAR_TOP
        var flags = PendingIntent.FLAG_UPDATE_CURRENT
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.M) {
            flags = flags or PendingIntent.FLAG_IMMUTABLE
        }
        val pending = PendingIntent.getActivity(this, 0, open, flags)
        val title = if (version.isNullOrEmpty()) {
            "新版本已下载"
        } else {
            "新版本 v$version 已下载"
        }
        val builder = NotificationCompat.Builder(this, NOTIFICATION_CHANNEL_ID)
            .setSmallIcon(android.R.drawable.stat_sys_download_done)
            .setContentTitle(title)
            .setContentText("点击打开应用完成安装")
            .setAutoCancel(true)
            .setContentIntent(pending)
        manager.notify(NOTIFICATION_ID, builder.build())
    }

    companion object {
        private const val NOTIFICATION_CHANNEL_ID = "app_update"
        private const val NOTIFICATION_ID = 20251
        private const val REQUEST_POST_NOTIFICATIONS = 20252
    }
}
