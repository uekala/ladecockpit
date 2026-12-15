package io.github.uekala.ladecockpit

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
import android.content.SharedPreferences
import android.content.pm.PackageManager
import android.net.Uri
import android.os.Build
import android.provider.Settings
import io.flutter.plugin.common.BinaryMessenger
import io.flutter.plugin.common.MethodChannel
import java.io.ByteArrayOutputStream
import java.io.IOException
import java.net.HttpURLConnection
import java.net.URL
import kotlin.concurrent.thread
import org.json.JSONException
import org.json.JSONObject

/**
 * Mitteilungen ohne fremden Dienst: Android weckt die App etwa alle 15 Minuten, sie fragt den eigenen Server
 * nach Neuem und zeigt es an. Gespeichert werden nur die Adressen, der Schlüssel (er darf beim Server nichts
 * außer Mitteilungen lesen), der Stand und die festen Texte, nie der Inhalt einer Mitteilung.
 *
 * Jede Art von Mitteilung hat ihren eigenen Kanal. So lassen sich Arten einzeln abschalten und Töne wählen, in
 * den Einstellungen von Android.
 */
object Mitteilungen {
    private const val CHANNEL = "ladecockpit/mitteilungen"
    private const val COLOR = 0xFF35C46A.toInt()
    private const val JOB = 4711
    private const val JOB_SOON = 4712
    private const val PERMISSION = 4713
    private const val OPEN = "$CHANNEL.OEFFNEN"
    private const val TARGET = "ziel"
    private const val EVERY_MS = 15 * 60 * 1000L
    private const val MAX_ANSWER = 256 * 1024
    private var asked: MethodChannel.Result? = null
    private var channel: MethodChannel? = null
    private var target: String? = null

    private fun store(context: Context): SharedPreferences =
        context.getSharedPreferences("mitteilungen", Context.MODE_PRIVATE)

    fun attach(activity: Activity, messenger: BinaryMessenger) {
        // Nach einem Update der App oder einem erzwungenen Stopp läuft der Auftrag sonst nicht weiter.
        if (isOn(activity)) schedule(activity, replace = false)
        // Aus der Liste der offenen Apps gestartet, trägt die App noch die alte Mitteilung bei sich.
        if (activity.intent.flags and Intent.FLAG_ACTIVITY_LAUNCHED_FROM_HISTORY == 0) remember(activity.intent)
        val calls = MethodChannel(messenger, CHANNEL)
        channel = calls
        calls.setMethodCallHandler { call, result ->
            when (call.method) {
                "isOn" -> result.success(isOn(activity))
                // Wohin die angetippte Mitteilung führt, genau einmal.
                "takeTarget" -> {
                    result.success(target)
                    target = null
                }
                "askPermission" -> askPermission(activity, result)
                "turnOn" -> {
                    val texts = JSONObject(call.argument<Map<String, Any>>("texts").orEmpty())
                    val quiet = call.argument<Boolean>("quiet") ?: false
                    store(activity).edit()
                        .putString("urls", call.argument<List<String>>("urls").orEmpty().joinToString("\n"))
                        .putString("token", call.argument<String>("token"))
                        .putLong("after", (call.argument<Number>("after") ?: 0).toLong())
                        .putString("texts", texts.toString())
                        .apply()
                    channels(activity)
                    schedule(activity, replace = true)
                    if (!quiet) show(activity, 0, "", texts.optString("onTitle"), texts.optString("onText"), "")
                    result.success(null)
                }
                "turnOff" -> {
                    turnOff(activity)
                    result.success(null)
                }
                "setUrls" -> {
                    val urls = call.argument<List<String>>("urls").orEmpty().joinToString("\n")
                    store(activity).edit().putString("urls", urls).apply()
                    result.success(null)
                }
                "openSettings" -> {
                    openSettings(activity)
                    result.success(null)
                }
                else -> result.notImplemented()
            }
        }
    }

    private fun remember(intent: Intent) {
        if (intent.action == OPEN) target = intent.getStringExtra(TARGET)
    }

    /** Eine Mitteilung wurde angetippt, während die App schon lief. */
    fun opened(intent: Intent) {
        remember(intent)
        if (target != null) channel?.invokeMethod("opened", null)
    }

    private fun isOn(context: Context) = store(context).getString("token", null) != null

    private fun turnOff(context: Context) {
        val scheduler = context.getSystemService(JobScheduler::class.java)
        scheduler.cancel(JOB)
        scheduler.cancel(JOB_SOON)
        store(context).edit().clear().apply()
    }

    private fun schedule(context: Context, replace: Boolean) {
        val scheduler = context.getSystemService(JobScheduler::class.java)
        if (!replace && scheduler.getPendingJob(JOB) != null) return
        scheduler.schedule(
            JobInfo.Builder(JOB, ComponentName(context, MitteilungenJob::class.java))
                .setRequiredNetworkType(JobInfo.NETWORK_TYPE_ANY)
                .setPeriodic(EVERY_MS)
                .setPersisted(true)
                .build(),
        )
    }

    /** Der Server erwartet bald etwas Neues: einmal früher nachsehen als im gewohnten Takt. */
    fun scheduleSoon(context: Context, seconds: Long) {
        val wait = seconds.coerceIn(60, 900) * 1000
        context.getSystemService(JobScheduler::class.java).schedule(
            JobInfo.Builder(JOB_SOON, ComponentName(context, MitteilungenJob::class.java))
                .setRequiredNetworkType(JobInfo.NETWORK_TYPE_ANY)
                .setMinimumLatency(wait)
                .build(),
        )
    }

    private fun askPermission(activity: Activity, result: MethodChannel.Result) {
        if (Build.VERSION.SDK_INT < Build.VERSION_CODES.TIRAMISU ||
            activity.checkSelfPermission(Manifest.permission.POST_NOTIFICATIONS) == PackageManager.PERMISSION_GRANTED
        ) {
            result.success(activity.getSystemService(NotificationManager::class.java).areNotificationsEnabled())
            return
        }
        asked?.success(false)
        asked = result
        activity.requestPermissions(arrayOf(Manifest.permission.POST_NOTIFICATIONS), PERMISSION)
    }

    fun permissionAnswered(requestCode: Int, grantResults: IntArray) {
        if (requestCode != PERMISSION) return
        asked?.success(grantResults.firstOrNull() == PackageManager.PERMISSION_GRANTED)
        asked = null
    }

    private fun openSettings(activity: Activity) {
        val intent = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) {
            Intent(Settings.ACTION_APP_NOTIFICATION_SETTINGS)
                .putExtra(Settings.EXTRA_APP_PACKAGE, activity.packageName)
        } else {
            Intent(Settings.ACTION_APPLICATION_DETAILS_SETTINGS)
                .setData(Uri.fromParts("package", activity.packageName, null))
        }
        activity.startActivity(intent)
    }

    /**
     * Fragt einmal nach und zeigt, was neu ist. Läuft nicht im Hauptthread. Gibt zurück, nach wie vielen
     * Sekunden der Server eine weitere Nachfrage empfiehlt; 0 heißt: im gewohnten Takt.
     */
    fun check(context: Context): Long {
        val saved = store(context)
        val token = saved.getString("token", null) ?: return 0
        val urls = saved.getString("urls", null).orEmpty().split("\n").filter { it.isNotEmpty() }
        for (url in urls) {
            try {
                val body = ask("$url/api/notices/new?after=${saved.getLong("after", 0)}", token)
                // Inzwischen aus- oder neu eingeschaltet: Dieser Stand gilt nicht mehr.
                if (saved.getString("token", null) != token) return 0
                if (body == null) {
                    // Der Server kennt dieses Handy nicht mehr.
                    turnOff(context)
                    return 0
                }
                val answer = JSONObject(body)
                val items = answer.getJSONArray("items")
                for (index in 0 until items.length()) {
                    val item = items.getJSONObject(index)
                    show(
                        context,
                        item.getLong("id").toInt(),
                        item.getString("kind"),
                        item.getString("title"),
                        item.getString("message"),
                        item.getString("target"),
                    )
                }
                saved.edit().putLong("after", answer.getLong("after")).apply()
                return answer.optLong("soon", 0)
            } catch (_: IOException) {
                continue
            } catch (_: JSONException) {
                continue
            }
        }
        return 0
    }

    /** Die Antwort des Servers; null, wenn er den Schlüssel ablehnt. */
    private fun ask(address: String, token: String): String? {
        val connection = URL(address).openConnection() as HttpURLConnection
        try {
            connection.connectTimeout = 8_000
            connection.readTimeout = 15_000
            connection.instanceFollowRedirects = false
            connection.setRequestProperty("Accept", "application/json")
            connection.setRequestProperty("Authorization", "Bearer $token")
            val status = connection.responseCode
            // In einem fremden WLAN kann unter der Heimadresse ein anderes Gerät ablehnen; das zählt nicht.
            if (status == HttpURLConnection.HTTP_UNAUTHORIZED && connection.getHeaderField("X-Notices") == "off") {
                return null
            }
            if (status != HttpURLConnection.HTTP_OK) throw IOException("HTTP $status")
            return connection.inputStream.use { input ->
                val out = ByteArrayOutputStream()
                val buffer = ByteArray(8192)
                while (true) {
                    val count = input.read(buffer)
                    if (count < 0) break
                    out.write(buffer, 0, count)
                    if (out.size() > MAX_ANSWER) throw IOException("Antwort zu groß")
                }
                String(out.toByteArray(), Charsets.UTF_8)
            }
        } finally {
            connection.disconnect()
        }
    }

    private fun texts(context: Context): JSONObject = try {
        JSONObject(store(context).getString("texts", null) ?: "{}")
    } catch (_: JSONException) {
        JSONObject()
    }

    /** Legt für jede Art einen Kanal an; was der Nutzer daran geändert hat, bleibt. */
    private fun channels(context: Context): List<String> {
        val names = texts(context).optJSONObject("channels") ?: JSONObject()
        val ids = names.keys().asSequence().toList()
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) {
            val manager = context.getSystemService(NotificationManager::class.java)
            for (id in ids) {
                val name = names.optString(id)
                manager.createNotificationChannel(
                    NotificationChannel(id, name, NotificationManager.IMPORTANCE_DEFAULT),
                )
            }
        }
        return ids
    }

    private fun show(context: Context, id: Int, kind: String, title: String, message: String, target: String) {
        val known = channels(context)
        // Eine Art, die diese App noch nicht kennt, lieber im ersten Kanal zeigen als verschlucken.
        val channelId = if (kind in known) kind else known.firstOrNull() ?: return
        // Die Nummer der Mitteilung hält die Ziele auseinander; sonst teilten sich alle das letzte.
        val open = PendingIntent.getActivity(
            context,
            id,
            Intent(context, MainActivity::class.java)
                .setAction(OPEN)
                .putExtra(TARGET, target)
                .addFlags(Intent.FLAG_ACTIVITY_NEW_TASK or Intent.FLAG_ACTIVITY_SINGLE_TOP),
            PendingIntent.FLAG_IMMUTABLE or PendingIntent.FLAG_UPDATE_CURRENT,
        )
        // Auf dem Sperrbildschirm steht ohne Entsperren nur, dass es etwas gibt.
        val texts = texts(context)
        val locked = builder(context, channelId)
            .setContentTitle(texts.optString("app"))
            .setContentText(texts.optString("locked"))
            .build()
        context.getSystemService(NotificationManager::class.java).notify(
            id,
            builder(context, channelId)
                .setContentTitle(title)
                .setContentText(message)
                .setStyle(Notification.BigTextStyle().bigText(message))
                .setContentIntent(open)
                // Ohne eigene Gruppe bündelt Android sie, und ein Tipp auf das Bündel öffnet nur die App.
                .setGroup("mitteilung-$id")
                .setAutoCancel(true)
                .setVisibility(Notification.VISIBILITY_PRIVATE)
                .setPublicVersion(locked)
                .build(),
        )
    }

    @Suppress("DEPRECATION")
    private fun builder(context: Context, channelId: String): Notification.Builder {
        val builder = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) {
            Notification.Builder(context, channelId)
        } else {
            Notification.Builder(context)
        }
        return builder.setSmallIcon(R.drawable.ic_mitteilung).setColor(COLOR)
    }
}

/** Der Auftrag, den Android regelmäßig startet, auch wenn die App zu ist. */
class MitteilungenJob : JobService() {
    override fun onStartJob(params: JobParameters): Boolean {
        val context = applicationContext
        thread(name = "mitteilungen") {
            var soon = 0L
            try {
                soon = Mitteilungen.check(context)
            } finally {
                jobFinished(params, false)
            }
            // Erst nach dem Ende: Ein neuer Auftrag mit derselben Nummer bräche den laufenden ab.
            if (soon > 0) Mitteilungen.scheduleSoon(context, soon)
        }
        return true
    }

    override fun onStopJob(params: JobParameters): Boolean = false
}
