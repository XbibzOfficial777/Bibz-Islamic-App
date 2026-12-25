package com.all.bibz

import android.app.Service
import android.content.Context
import android.content.Intent
import android.os.IBinder
import androidx.core.content.ContextCompat

/**
 * Foreground service penunggu sholat berikutnya.
 *
 * Notifikasi "Sedang Menunggu Sholat {nama}" ditopang service ini
 * (bukan notifikasi lepas), supaya app tetap berjalan di latar
 * belakang setelah dibersihkan dari recent apps/di-close:
 * service sticky, stopWithTask=false di manifest, dan alarm exact
 * dipegang AlarmManager sistem sehingga tetap bunyi walau proses
 * app mati. Batas jujur Android/HyperOS: force stop manual dari
 * Settings menghentikan semuanya sampai app dibuka lagi.
 */
class AdhanWaitingService : Service() {
    companion object {
        const val NOTIFICATION_ID = 6900

        fun start(context: Context) {
            try {
                ContextCompat.startForegroundService(
                    context,
                    Intent(context, AdhanWaitingService::class.java),
                )
            } catch (_: Throwable) {
                // Start FGS dari latar belakang bisa ditolak Android
                // 12+ di jalur tertentu; notifikasi menunggu biasa
                // tetap dipasang pemanggil sebagai cadangan dan alarm
                // exact tetap dipegang sistem.
            }
        }

        fun stop(context: Context) {
            try {
                context.stopService(Intent(context, AdhanWaitingService::class.java))
            } catch (_: Throwable) {
            }
        }
    }

    override fun onBind(intent: Intent?): IBinder? = null

    override fun onStartCommand(intent: Intent?, flags: Int, startId: Int): Int {
        val notification = AdhanAlarmScheduler.buildWaitingNotification(this)
        if (notification == null) {
            // Tidak ada alarm berikutnya: tidak perlu hidup di latar.
            stopSelf()
            return START_NOT_STICKY
        }
        startForeground(NOTIFICATION_ID, notification)
        // Sticky: bila proses dibunuh sistem, service dibuat ulang
        // dan notifikasi menunggu tampil lagi.
        return START_STICKY
    }

    override fun onTaskRemoved(rootIntent: Intent?) {
        // App dibersihkan dari recent apps: jadwalkan ulang alarm
        // tersimpan dan pastikan notifikasi menunggu tetap tampil.
        // Service sendiri tidak berhenti (stopWithTask=false).
        AdhanAlarmScheduler.rescheduleSaved(this)
        super.onTaskRemoved(rootIntent)
    }
}
