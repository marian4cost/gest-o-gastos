package com.marianacosta.gastos

import android.Manifest
import android.app.Activity
import android.app.Notification
import android.app.NotificationChannel
import android.app.NotificationManager
import android.app.PendingIntent
import android.app.job.JobInfo
import android.app.job.JobParameters
import android.app.job.JobScheduler
import android.app.job.JobService
import android.content.ComponentName
import android.content.Context
import android.content.Intent
import android.content.pm.PackageManager
import android.os.Build
import android.os.Handler
import android.os.Looper
import io.flutter.plugin.common.BinaryMessenger
import io.flutter.plugin.common.MethodChannel
import org.json.JSONObject
import java.net.URL
import javax.net.ssl.HttpsURLConnection

class UpdateNotifications(private val activity: Activity) {
    fun register(messenger: BinaryMessenger) {
        MethodChannel(messenger, "gastos/avisos").setMethodCallHandler { call, result ->
            if (call.method != "enable") {
                result.notImplemented()
                return@setMethodCallHandler
            }
            createChannel(activity)
            val scheduler = activity.getSystemService(JobScheduler::class.java)
            val job = JobInfo.Builder(JOB_ID, ComponentName(activity, ReleaseCheckJob::class.java))
                .setRequiredNetworkType(JobInfo.NETWORK_TYPE_ANY)
                .setPeriodic(6L * 60 * 60 * 1000)
                .setPersisted(true)
                .build()
            if (scheduler.schedule(job) != JobScheduler.RESULT_SUCCESS) {
                result.error("schedule", "O Android não conseguiu agendar avisos.", null)
                return@setMethodCallHandler
            }
            if (Build.VERSION.SDK_INT >= 33 &&
                activity.checkSelfPermission(Manifest.permission.POST_NOTIFICATIONS) != PackageManager.PERMISSION_GRANTED
            ) {
                activity.requestPermissions(arrayOf(Manifest.permission.POST_NOTIFICATIONS), JOB_ID)
            }
            result.success(null)
        }
    }
}

class ReleaseCheckJob : JobService() {
    private var active: JobParameters? = null

    override fun onStartJob(params: JobParameters): Boolean {
        active = params
        Thread {
            val release = try {
                newerRelease()
            } catch (_: Exception) {
                null
            }
            Handler(Looper.getMainLooper()).post {
                if (active === params) {
                    active = null
                    try {
                        if (release != null) notifyRelease(release)
                    } finally {
                        jobFinished(params, false)
                    }
                }
            }
        }.start()
        return true
    }

    override fun onStopJob(params: JobParameters): Boolean {
        if (active === params) active = null
        return false
    }

    @Suppress("DEPRECATION")
    private fun newerRelease(): String? {
        val notifications = getSystemService(NotificationManager::class.java)
        if (!notifications.areNotificationsEnabled()) return null
        if (Build.VERSION.SDK_INT >= 26 &&
            notifications.getNotificationChannel(CHANNEL_ID)?.importance == NotificationManager.IMPORTANCE_NONE
        ) return null
        val installed = packageManager.getPackageInfo(packageName, 0).versionName ?: return null
        val installedVersion = numericVersion(installed) ?: return null
        val connection = URL(RELEASE_ENDPOINT).openConnection() as HttpsURLConnection
        try {
            connection.connectTimeout = 8000
            connection.readTimeout = 8000
            connection.instanceFollowRedirects = false
            connection.setRequestProperty("Accept", "application/vnd.github+json")
            connection.setRequestProperty("User-Agent", "Gestao-de-gastos-Android")
            if (connection.responseCode != 200) return null
            val input = connection.inputStream.bufferedReader().use { reader ->
                val buffer = CharArray(65537)
                var count = 0
                while (count < buffer.size) {
                    val read = reader.read(buffer, count, buffer.size - count)
                    if (read < 0) break
                    count += read
                }
                if (count == buffer.size) return null
                String(buffer, 0, count)
            }
            val release = JSONObject(input)
            if (release.optBoolean("draft") || release.optBoolean("prerelease")) return null
            val tag = release.optString("tag_name")
            val version = numericVersion(tag) ?: return null
            val firstDifference = installedVersion.indices.firstOrNull {
                installedVersion[it] != version[it]
            } ?: return null
            if (version[firstDifference] <= installedVersion[firstDifference]) return null
            if (getSharedPreferences(PREFS, MODE_PRIVATE).getString("notified", null) == tag) return null
            val assets = release.optJSONArray("assets") ?: return null
            return (0 until assets.length()).mapNotNull(assets::optJSONObject).firstOrNull {
                it.optString("name") == "gestao-gastos-android.apk" &&
                    it.optString("state") == "uploaded" &&
                    it.optString("digest").matches(Regex("sha256:[0-9a-fA-F]{64}"))
            }?.let { tag }
        } finally {
            connection.disconnect()
        }
    }

    @Suppress("DEPRECATION")
    private fun notifyRelease(tag: String) {
        if (Build.VERSION.SDK_INT >= 33 &&
            checkSelfPermission(Manifest.permission.POST_NOTIFICATIONS) != PackageManager.PERMISSION_GRANTED
        ) return
        createChannel(this)
        val intent = packageManager.getLaunchIntentForPackage(packageName) ?: return
        intent.addFlags(Intent.FLAG_ACTIVITY_CLEAR_TOP or Intent.FLAG_ACTIVITY_SINGLE_TOP)
        val openApp = PendingIntent.getActivity(this, JOB_ID, intent, PendingIntent.FLAG_IMMUTABLE)
        val builder = if (Build.VERSION.SDK_INT >= 26) Notification.Builder(this, CHANNEL_ID)
            else Notification.Builder(this)
        val notification = builder
            .setSmallIcon(android.R.drawable.stat_sys_download_done)
            .setContentTitle("Gestão de gastos atualizado")
            .setContentText("A versão ${tag.removePrefix("v")} está disponível. Toque para abrir o app.")
            .setContentIntent(openApp)
            .setAutoCancel(true)
            .build()
        getSystemService(NotificationManager::class.java).notify(JOB_ID, notification)
        getSharedPreferences(PREFS, MODE_PRIVATE).edit().putString("notified", tag).apply()
    }
}

private fun numericVersion(value: String): List<Int>? {
    val match = Regex("^v?([0-9]{1,6})\\.([0-9]{1,6})\\.([0-9]{1,6})$").matchEntire(value)
        ?: return null
    return match.groupValues.drop(1).map(String::toInt)
}

private fun createChannel(context: Context) {
    if (Build.VERSION.SDK_INT >= 26) {
        context.getSystemService(NotificationManager::class.java).createNotificationChannel(
            NotificationChannel(CHANNEL_ID, "Atualizações do app", NotificationManager.IMPORTANCE_DEFAULT)
        )
    }
}

private const val JOB_ID = 82
private const val CHANNEL_ID = "gastos_atualizacoes"
private const val PREFS = "gastos_release_notifications"
private const val RELEASE_ENDPOINT = "https://api.github.com/repos/marian4cost/gest-o-gastos/releases/latest"
