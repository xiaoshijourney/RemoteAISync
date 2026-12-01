package com.remotaisync.remote_ai_sync

import android.content.Intent
import android.content.pm.PackageInfo
import android.net.Uri
import android.os.Build
import android.provider.Settings
import androidx.core.content.FileProvider
import io.flutter.plugin.common.BinaryMessenger
import io.flutter.plugin.common.MethodChannel
import java.io.File
import java.net.URL
import java.security.MessageDigest
import javax.net.ssl.HttpsURLConnection
import kotlin.concurrent.thread

internal class AndroidAppUpdate(private val activity: MainActivity) {
    private var busy = false

    fun register(messenger: BinaryMessenger) {
        MethodChannel(messenger, "com.remotaisync/app-update").setMethodCallHandler { call, result ->
            if (call.method != "install") {
                result.notImplemented()
                return@setMethodCallHandler
            }
            val url = call.argument<String>("url")
            val sha = call.argument<String>("sha256")
            val size = call.argument<Number>("size")?.toLong()
            val build = call.argument<Number>("build")?.toLong()
            if (url == null || !url.matches(Regex("https://ras\\.xiaoshijourney\\.com/api/v1/artifacts/[A-Za-z0-9_-]+")) ||
                sha == null || !sha.matches(Regex("[a-fA-F0-9]{64}")) ||
                size == null || size !in 1..(2L * 1024 * 1024 * 1024) || build == null
            ) {
                result.error("invalid_metadata", null, null)
                return@setMethodCallHandler
            }
            if (busy) {
                result.error("update_in_progress", null, null)
                return@setMethodCallHandler
            }
            if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O && !activity.packageManager.canRequestPackageInstalls()) {
                try {
                    activity.startActivity(Intent(Settings.ACTION_MANAGE_UNKNOWN_APP_SOURCES,
                        Uri.parse("package:${activity.packageName}")))
                    result.success("permission_required")
                } catch (_: Exception) {
                    result.error("installer_unavailable", null, null)
                }
                return@setMethodCallHandler
            }
            busy = true
            thread(name = "ras-apk-update") {
                val packageDir = File(activity.cacheDir, "apk-updates")
                val apk = File(packageDir, "RemoteAISync.apk")
                try {
                    val installed = activity.packageManager.getPackageInfo(activity.packageName, 0)
                    require(build > versionCode(installed))
                    check(packageDir.isDirectory || packageDir.mkdirs())
                    download(URL(url), apk, size, sha)
                    val archive = activity.packageManager.getPackageArchiveInfo(apk.path, 0)
                    require(archive != null && archive.packageName == activity.packageName && versionCode(archive) == build)
                    val uri = FileProvider.getUriForFile(activity, "${activity.packageName}.updates", apk)
                    activity.runOnUiThread {
                        try {
                            val intent = Intent(Intent.ACTION_VIEW).apply {
                                setDataAndType(uri, "application/vnd.android.package-archive")
                                addFlags(Intent.FLAG_GRANT_READ_URI_PERMISSION)
                            }
                            activity.startActivity(intent)
                            result.success("installer_opened")
                        } catch (_: Exception) {
                            apk.delete()
                            result.error("installer_unavailable", null, null)
                        } finally {
                            busy = false
                        }
                    }
                } catch (_: Exception) {
                    apk.delete()
                    activity.runOnUiThread {
                        busy = false
                        result.error("download_or_validation_failed", null, null)
                    }
                }
            }
        }
    }

    @Suppress("DEPRECATION")
    private fun versionCode(info: PackageInfo): Long =
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.P) info.longVersionCode else info.versionCode.toLong()

    private fun download(url: URL, apk: File, size: Long, expectedHash: String) {
        val connection = (url.openConnection() as HttpsURLConnection).apply {
            connectTimeout = 15000
            readTimeout = 15000
            instanceFollowRedirects = false
            setRequestProperty("Accept-Encoding", "identity")
        }
        try {
            check(connection.responseCode == 200)
            val digest = MessageDigest.getInstance("SHA-256")
            var received = 0L
            connection.inputStream.use { input ->
                apk.outputStream().buffered().use { output ->
                    val buffer = ByteArray(64 * 1024)
                    while (true) {
                        val count = input.read(buffer)
                        if (count == -1) break
                        received += count
                        check(received <= size)
                        digest.update(buffer, 0, count)
                        output.write(buffer, 0, count)
                    }
                }
            }
            val hash = digest.digest().joinToString("") { "%02x".format(it) }
            check(received == size && hash.equals(expectedHash, ignoreCase = true))
        } finally {
            connection.disconnect()
        }
    }
}
