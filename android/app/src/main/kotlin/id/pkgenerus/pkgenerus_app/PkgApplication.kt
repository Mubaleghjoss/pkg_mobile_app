package id.pkgenerus.pkgenerus_app

import android.app.Application
import android.app.NotificationChannel
import android.app.NotificationManager
import android.media.AudioAttributes
import android.net.Uri
import android.os.Build

class PkgApplication : Application() {
    override fun onCreate() {
        super.onCreate()
        // FCM may start the process to display a notification without a Flutter engine.
        if (Build.VERSION.SDK_INT < Build.VERSION_CODES.O) return
        val manager = getSystemService(NotificationManager::class.java) ?: return
        val audio = AudioAttributes.Builder()
            .setUsage(AudioAttributes.USAGE_NOTIFICATION)
            .setContentType(AudioAttributes.CONTENT_TYPE_SONIFICATION)
            .build()
        val channels = mapOf(
            "pkg_aktivitas" to "Aktivitas PKGenerus",
            "pkg_chat_v1" to "Pesan",
            "pkg_task_v1" to "Tugas & pengajuan",
            "pkg_success_v1" to "Verifikasi & pencapaian",
            "pkg_reminder_v1" to "Presensi & pengingat",
            "pkg_info_v1" to "Pengumuman & materi",
        )
        for ((id, label) in channels) {
            if (manager.getNotificationChannel(id) != null) continue
            val channel = NotificationChannel(id, label, NotificationManager.IMPORTANCE_HIGH)
            if (id.endsWith("_v1")) {
                // Use stable resource names, not numeric IDs that can change on update.
                val raw = id.removeSuffix("_v1")
                channel.setSound(Uri.parse("android.resource://$packageName/raw/$raw"), audio)
            } else {
                channel.description = "Pemberitahuan aktivitas PKGenerus."
            }
            manager.createNotificationChannel(channel)
        }
    }
}
