package com.all.bibz

import android.app.Notification
import android.app.NotificationChannel
import android.app.NotificationManager
import android.app.PendingIntent
import android.app.Service
import android.content.Intent
import android.media.AudioAttributes
import android.media.MediaPlayer
import android.os.Build
import android.os.IBinder
import androidx.core.app.NotificationCompat

class AdhanAudioService : Service() {
    companion object {
        private const val CHANNEL_ID = "quranx_adhan_playback_v1"
        private const val NOTIFICATION_ID = 6901
        private const val PREFS = "quranx_adhan_audio"
        private const val LAST_ERROR = "last_error"
        const val ACTION_STOP = "com.all.bibz.STOP_ADHAN"
        const val ACTION_REPOST = "com.all.bibz.REPOST_ADHAN_NOTIFICATION"

        fun start(
            context: android.content.Context,
            title: String? = null,
            body: String? = null,
            forceSound: Boolean = false,
        ) {
            val intent = Intent(context, AdhanAudioService::class.java).apply {
                putExtra("title", title ?: "Waktu sholat")
                putExtra("body", body ?: "Waktu sholat telah masuk")
                putExtra("force_sound", forceSound)
            }
            androidx.core.content.ContextCompat.startForegroundService(context, intent)
        }
    }

    private var player: MediaPlayer? = null
    private var lastIntent: Intent? = null
    // Notifikasi senyap (suara nonaktif) harus tetap tampil setelah
    // service berhenti; onDestroy tidak boleh menghapusnya.
    private var keepNotification = false

    override fun onCreate() {
        super.onCreate()
        createPlaybackChannel()
    }

    override fun onStartCommand(intent: Intent?, flags: Int, startId: Int): Int {
        if (intent?.action == ACTION_STOP) {
            // Tombol "Hentikan" di notifikasi adzan: adzan berhenti,
            // notifikasi baru hilang, lanjut menunggu sholat berikutnya.
            stopPlayer()
            stopForeground(STOP_FOREGROUND_REMOVE)
            AdhanAlarmScheduler.refreshWaitingNotification(this)
            stopSelf()
            return START_NOT_STICKY
        }
        if (intent?.action == ACTION_REPOST) {
            // Android 14+ mengizinkan swipe notifikasi foreground
            // service; selama adzan masih bunyi, tampilkan lagi.
            // Satu-satunya jalan menghilangkan: tombol Hentikan.
            if (player != null) {
                val manager = getSystemService(NotificationManager::class.java)
                manager.notify(NOTIFICATION_ID, playbackNotification(lastIntent))
            }
            return START_NOT_STICKY
        }
        // Dedupe: alarm ganda untuk sholat yang sama (payload sama
        // dalam 10 menit) tidak memutar adzan/notifikasi kedua.
        val payload = intent?.getStringExtra("payload") ?: ""
        val prefs = getSharedPreferences(PREFS, MODE_PRIVATE)
        val now = System.currentTimeMillis()
        if (payload.isNotEmpty() &&
            payload == prefs.getString("last_payload", null) &&
            now - prefs.getLong("last_payload_at", 0L) < 10 * 60 * 1000L
        ) {
            return START_NOT_STICKY
        }
        if (payload.isNotEmpty()) {
            prefs.edit().putString("last_payload", payload)
                .putLong("last_payload_at", now).apply()
        }
        lastIntent = intent
        // Suara adzan nonaktif (setting user, dibaca dari prefs yang
        // sama walau app ditutup/reboot): notifikasi tetap muncul
        // satu, di lock screen, bisa ditutup normal, tanpa suara
        // dan tanpa tombol Hentikan.
        val soundEnabled = intent?.getBooleanExtra("force_sound", false) == true ||
            prefs.getBoolean("sound_enabled", true)
        if (!soundEnabled) {
            startForeground(
                NOTIFICATION_ID,
                playbackNotification(intent, soundEnabled = false),
            )
            AdhanAlarmScheduler.refreshWaitingNotification(this)
            keepNotification = true
            // Lepas dari foreground tapi notifikasi tetap tampil.
            if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.N) {
                stopForeground(STOP_FOREGROUND_DETACH)
            } else {
                @Suppress("DEPRECATION")
                stopForeground(false)
            }
            stopSelf()
            return START_NOT_STICKY
        }
        startForeground(NOTIFICATION_ID, playbackNotification(intent))
        playAdhan()
        // Perbarui notifikasi "Sedang Menunggu Sholat ..." ke jadwal
        // berikutnya dari daftar alarm tersimpan yang sama.
        AdhanAlarmScheduler.refreshWaitingNotification(this)
        return START_NOT_STICKY
    }

    private fun playAdhan() {
        stopPlayer()
        getSharedPreferences(PREFS, MODE_PRIVATE).edit().remove(LAST_ERROR).apply()
        try {
            val mediaPlayer = MediaPlayer()
            mediaPlayer.setAudioAttributes(
                AudioAttributes.Builder()
                    .setUsage(AudioAttributes.USAGE_ALARM)
                    .setContentType(AudioAttributes.CONTENT_TYPE_MUSIC)
                    .build(),
            )
            // Nada pilihan user (file hasil unduhan) didahulukan; bila
            // file hilang/rusak, kembali ke nada bawaan lokal.
            val soundFile = getSharedPreferences(PREFS, MODE_PRIVATE)
                .getString("sound_file", null)
                ?.let { java.io.File(it) }
                ?.takeIf { it.exists() && it.length() > 0 }
            if (soundFile != null) {
                mediaPlayer.setDataSource(soundFile.absolutePath)
            } else {
                val afd = resources.openRawResourceFd(R.raw.quranx_adhan)
                    ?: throw IllegalStateException("Resource quranx_adhan tidak tersedia")
                afd.use { descriptor ->
                    mediaPlayer.setDataSource(
                        descriptor.fileDescriptor,
                        descriptor.startOffset,
                        descriptor.length,
                    )
                }
            }
            mediaPlayer.setOnPreparedListener {
                getSharedPreferences(PREFS, MODE_PRIVATE).edit().remove(LAST_ERROR).apply()
                it.start()
            }
            mediaPlayer.setOnCompletionListener {
                it.release()
                player = null
                stopForeground(STOP_FOREGROUND_REMOVE)
                AdhanAlarmScheduler.refreshWaitingNotification(this)
                stopSelf()
            }
            mediaPlayer.setOnErrorListener { _, what, extra ->
                recordError("MediaPlayer gagal memutar audio adzan (what=$what, extra=$extra)")
                stopPlayer()
                stopSelf()
                true
            }
            player = mediaPlayer
            mediaPlayer.prepareAsync()
        } catch (error: Throwable) {
            recordError(error.message ?: error.javaClass.simpleName)
            stopSelf()
        }
    }

    private fun stopPlayer() {
        player?.let {
            try {
                it.stop()
            } catch (_: IllegalStateException) {
                // The player may still be preparing asynchronously.
            }
            it.release()
        }
        player = null
    }

    private fun recordError(message: String) {
        getSharedPreferences(PREFS, MODE_PRIVATE)
            .edit()
            .putString(LAST_ERROR, message)
            .apply()
    }

    private fun playbackNotification(
        intent: Intent?,
        soundEnabled: Boolean = true,
    ): Notification {
        val launchIntent = packageManager.getLaunchIntentForPackage(packageName)
        val pendingIntent = launchIntent?.let {
            PendingIntent.getActivity(
                this,
                6902,
                it,
                PendingIntent.FLAG_UPDATE_CURRENT or PendingIntent.FLAG_IMMUTABLE,
            )
        }
        val stopIntent = Intent(this, AdhanAudioService::class.java).apply {
            action = ACTION_STOP
        }
        val stopPendingIntent = PendingIntent.getService(
            this,
            6903,
            stopIntent,
            PendingIntent.FLAG_UPDATE_CURRENT or PendingIntent.FLAG_IMMUTABLE,
        )
        val repostIntent = Intent(this, AdhanAudioService::class.java).apply {
            action = ACTION_REPOST
        }
        val repostPendingIntent = PendingIntent.getService(
            this,
            6905,
            repostIntent,
            PendingIntent.FLAG_UPDATE_CURRENT or PendingIntent.FLAG_IMMUTABLE,
        )
        val builder = NotificationCompat.Builder(this, CHANNEL_ID)
            .setSmallIcon(R.drawable.ic_stat_adhan)
            .setContentTitle(intent?.getStringExtra("title") ?: "Waktu sholat")
            .setContentText(
                intent?.getStringExtra("body") ?: "Audio adzan sedang diputar",
            )
            .setCategory(NotificationCompat.CATEGORY_ALARM)
            .setPriority(NotificationCompat.PRIORITY_MAX)
            .setVisibility(NotificationCompat.VISIBILITY_PUBLIC)
            .setSilent(true)
            .setContentIntent(pendingIntent)
            .setFullScreenIntent(pendingIntent, true)
        if (soundEnabled) {
            // Tidak bisa di-hide/dihapus selama adzan berkumandang:
            // ongoing + tidak auto-cancel; bila OS tetap mengizinkan
            // swipe, deleteIntent menampilkan lagi selama masih bunyi.
            builder
                .setOngoing(true)
                .setAutoCancel(false)
                .setDeleteIntent(repostPendingIntent)
                .addAction(
                    R.drawable.ic_stat_adhan,
                    "Hentikan",
                    stopPendingIntent,
                )
        } else {
            // Suara nonaktif: notifikasi biasa, bisa ditutup normal,
            // tidak ada yang perlu dihentikan.
            builder
                .setOngoing(false)
                .setAutoCancel(true)
        }
        return builder.build()
    }

    private fun createPlaybackChannel() {
        if (Build.VERSION.SDK_INT < Build.VERSION_CODES.O) return
        val manager = getSystemService(NotificationManager::class.java)
        manager.createNotificationChannel(
            NotificationChannel(
                CHANNEL_ID,
                "Pemutaran audio adzan QuranX",
                NotificationManager.IMPORTANCE_HIGH,
            ).apply {
                description = "Adzan berbunyi — tampil di lock screen, ada tombol Hentikan"
                lockscreenVisibility = Notification.VISIBILITY_PUBLIC
                setSound(null, null)
                enableVibration(false)
            },
        )
    }

    override fun onDestroy() {
        stopPlayer()
        if (keepNotification) {
            super.onDestroy()
            return
        }
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.N) {
            stopForeground(STOP_FOREGROUND_REMOVE)
        } else {
            @Suppress("DEPRECATION")
            stopForeground(true)
        }
        super.onDestroy()
    }

    override fun onBind(intent: Intent?): IBinder? = null
}
