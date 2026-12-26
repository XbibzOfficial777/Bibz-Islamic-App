package com.all.bibz

import android.content.ContentUris
import android.content.ContentValues
import android.os.Build
import android.os.Bundle
import android.os.Environment
import android.provider.MediaStore
import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel
import java.io.File

class MainActivity : FlutterActivity() {
    companion object {
        private const val CHANNEL = "quranx/diagnostics"
        private const val ADHAN_CHANNEL = "quranx/adhan_audio"
        private const val UPDATER_CHANNEL = "quranx/updater"
        private const val ADHAN_PREFS = "quranx_adhan_audio"
        private const val DIRECTORY_NAME = "QuranX/Logs"
        private val MEDIA_RELATIVE_PATH = "${Environment.DIRECTORY_DOWNLOADS}/$DIRECTORY_NAME/"
    }

    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        if (Build.VERSION.SDK_INT <= Build.VERSION_CODES.P &&
            checkSelfPermission(android.Manifest.permission.WRITE_EXTERNAL_STORAGE) !=
            android.content.pm.PackageManager.PERMISSION_GRANTED
        ) {
            requestPermissions(
                arrayOf(android.Manifest.permission.WRITE_EXTERNAL_STORAGE),
                4201,
            )
        }
        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, CHANNEL)
            .setMethodCallHandler { call, result ->
                try {
                    when (call.method) {
                        "writeLog" -> {
                            val fileName = validName(call.argument<String>("fileName"))
                            val contents = call.argument<String>("contents")
                                ?: throw IllegalArgumentException("Log contents are required")
                            result.success(writeLog(fileName, contents))
                        }
                        "listLogs" -> result.success(listLogs())
                        "deleteLog" -> {
                            val fileName = validName(call.argument<String>("fileName"))
                            result.success(deleteLog(fileName))
                        }
                        "deleteAllLogs" -> {
                            deleteAllLogs()
                            result.success(true)
                        }
                        "getLogDirectory" -> result.success(logDirectoryDescription())
                        else -> result.notImplemented()
                    }
                } catch (error: Exception) {
                    result.error("DIAGNOSTIC_STORAGE", error.message, null)
                            }
        }
        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, UPDATER_CHANNEL)
            .setMethodCallHandler { call, result ->
                try {
                    when (call.method) {
                        "installedVersion" -> {
                            // versionName paket yang benar-benar terpasang;
                            // updater membandingkan ini dengan tag release.
                            @Suppress("DEPRECATION")
                            val info = packageManager.getPackageInfo(packageName, 0)
                            result.success(info.versionName)
                        }
                        "installApk" -> {
                            val path = call.argument<String>("path")
                                ?: throw IllegalArgumentException("path required")
                            result.success(installApk(path))
                        }
                        else -> result.notImplemented()
                    }
                } catch (error: Exception) {
                    result.error("UPDATER", error.message, null)
                }
            }
        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, ADHAN_CHANNEL)
            .setMethodCallHandler { call, result ->
                try {
                    when (call.method) {
                        "playAdhanNow" -> {
                            // Uji audio eksplisit dari user: tetap bunyi
                            // walau suara adzan terjadwal nonaktif.
                            AdhanAudioService.start(this, forceSound = true)
                            result.success(null)
                        }
                        "setAdhanSoundEnabled" -> {
                            val enabled = call.argument<Boolean>("enabled")
                                ?: true
                            getSharedPreferences(ADHAN_PREFS, MODE_PRIVATE)
                                .edit()
                                .putBoolean("sound_enabled", enabled)
                                .apply()
                            result.success(null)
                        }
                        "scheduleAdhanAlarms" -> {
                            val alarms = call.argument<List<Map<String, Any?>>>("alarms")
                                ?: emptyList()
                            AdhanAlarmScheduler.schedule(this, alarms)
                            result.success(null)
                        }
                        "cancelAdhanAlarms" -> {
                            AdhanAlarmScheduler.cancel(this)
                            result.success(null)
                        }
                        "setAdhanSoundFile" -> {
                            val path = call.argument<String>("path")
                            getSharedPreferences(ADHAN_PREFS, MODE_PRIVATE)
                                .edit()
                                .apply {
                                    if (path.isNullOrBlank()) {
                                        remove("sound_file")
                                    } else {
                                        putString("sound_file", path)
                                    }
                                }
                                .apply()
                            result.success(null)
                        }
                        "getLastAdhanAudioError" -> result.success(
                            getSharedPreferences(ADHAN_PREFS, MODE_PRIVATE)
                                .getString("last_error", null),
                        )
                        "isIgnoringBatteryOptimizations" -> {
                            val powerManager = getSystemService(
                                android.os.PowerManager::class.java,
                            )
                            result.success(
                                powerManager.isIgnoringBatteryOptimizations(
                                    packageName,
                                ),
                            )
                        }
                        "requestIgnoreBatteryOptimizations" -> {
                            val intent = android.content.Intent(
                                android.provider.Settings
                                    .ACTION_REQUEST_IGNORE_BATTERY_OPTIMIZATIONS,
                                android.net.Uri.parse("package:$packageName"),
                            )
                            startActivity(intent)
                            result.success(null)
                        }
                        "openAutoStartSettings" -> {
                            // Xiaomi/HyperOS: halaman autostart MIUI.
                            // OEM lain: jatuh ke pengaturan aplikasi.
                            val candidates = listOf(
                                android.content.ComponentName(
                                    "com.miui.securitycenter",
                                    "com.miui.permcenter.autostart" +
                                        ".AutoStartManagementActivity",
                                ),
                                android.content.ComponentName(
                                    "com.miui.securitycenter",
                                    "com.miui.appmanager" +
                                        ".ApplicationsDetailsActivity",
                                ),
                            )
                            var opened = false
                            for (component in candidates) {
                                try {
                                    startActivity(
                                        android.content.Intent().apply {
                                            this.component = component
                                            putExtra("package_name", packageName)
                                        },
                                    )
                                    opened = true
                                    break
                                } catch (_: Exception) {
                                    // Coba kandidat berikutnya.
                                }
                            }
                            if (!opened) {
                                startActivity(
                                    android.content.Intent(
                                        android.provider.Settings
                                            .ACTION_APPLICATION_DETAILS_SETTINGS,
                                        android.net.Uri.parse(
                                            "package:$packageName",
                                        ),
                                    ),
                                )
                            }
                            result.success(null)
                        }
                        "clearLastAdhanAudioError" -> {
                            getSharedPreferences(ADHAN_PREFS, MODE_PRIVATE)
                                .edit()
                                .remove("last_error")
                                .apply()
                            result.success(null)
                        }
                        else -> result.notImplemented()
                    }
                } catch (error: Throwable) {
                    result.error("ADHAN_AUDIO", error.message, null)
                }
            }
    }

    private fun validName(value: String?): String {
        val name = value ?: throw IllegalArgumentException("Log filename is required")
        require(name.matches(Regex("QuranX_Log_[A-Za-z0-9_-]+\\.txt"))) {
            "Invalid diagnostic filename"
        }
        return name
    }

    private fun legacyDirectory(): File {
        val directory = File(Environment.getExternalStorageDirectory(), DIRECTORY_NAME)
        if (!directory.exists() && !directory.mkdirs()) {
            throw IllegalStateException("Unable to create ${directory.path}")
        }
        return directory
    }

    private fun logDirectoryDescription(): String {
        return if (Build.VERSION.SDK_INT <= Build.VERSION_CODES.P) {
            legacyDirectory().path
        } else {
            "${Environment.DIRECTORY_DOWNLOADS}/$DIRECTORY_NAME"
        }
    }

    private fun writeLog(fileName: String, contents: String): Map<String, String> {
        if (Build.VERSION.SDK_INT <= Build.VERSION_CODES.P) {
            val file = File(legacyDirectory(), fileName)
            file.writeText(contents, Charsets.UTF_8)
            return mapOf(
                "name" to fileName,
                "path" to file.path,
                "displayPath" to file.path,
            )
        }

        val values = ContentValues().apply {
            put(MediaStore.Downloads.DISPLAY_NAME, fileName)
            put(MediaStore.Downloads.MIME_TYPE, "text/plain")
            put(MediaStore.Downloads.RELATIVE_PATH, MEDIA_RELATIVE_PATH)
            put(MediaStore.Downloads.IS_PENDING, 1)
        }
        val collection = MediaStore.Downloads.getContentUri(MediaStore.VOLUME_EXTERNAL_PRIMARY)
        val uri = contentResolver.insert(collection, values)
            ?: throw IllegalStateException("Unable to create diagnostic file")
        try {
            contentResolver.openOutputStream(uri)?.use { output ->
                output.write(contents.toByteArray(Charsets.UTF_8))
                output.flush()
            } ?: throw IllegalStateException("Unable to open diagnostic file")
            contentResolver.update(
                uri,
                ContentValues().apply { put(MediaStore.Downloads.IS_PENDING, 0) },
                null,
                null,
            )
            return mapOf(
                "name" to fileName,
                "path" to uri.toString(),
                "displayPath" to "${Environment.DIRECTORY_DOWNLOADS}/$DIRECTORY_NAME",
                "id" to uri.toString(),
            )
        } catch (error: Exception) {
            contentResolver.delete(uri, null, null)
            throw error
        }
    }

    private fun listLogs(): List<Map<String, String>> {
        if (Build.VERSION.SDK_INT <= Build.VERSION_CODES.P) {
            return legacyDirectory().listFiles()
                ?.filter { it.isFile && it.name.endsWith(".txt") }
                ?.sortedByDescending { it.name }
                ?.map {
                    mapOf(
                        "name" to it.name,
                        "path" to it.path,
                        "displayPath" to it.path,
                    )
                }
                ?: emptyList()
        }

        val logs = mutableListOf<Map<String, String>>()
        val projection = arrayOf(
            MediaStore.Downloads._ID,
            MediaStore.Downloads.DISPLAY_NAME,
        )
        val selection = "${MediaStore.Downloads.RELATIVE_PATH} = ?"
        contentResolver.query(
            MediaStore.Downloads.getContentUri(MediaStore.VOLUME_EXTERNAL_PRIMARY),
            projection,
            selection,
            arrayOf(MEDIA_RELATIVE_PATH),
            "${MediaStore.Downloads.DISPLAY_NAME} DESC",
        )?.use { cursor ->
            val idColumn = cursor.getColumnIndexOrThrow(MediaStore.Downloads._ID)
            val nameColumn = cursor.getColumnIndexOrThrow(MediaStore.Downloads.DISPLAY_NAME)
            while (cursor.moveToNext()) {
                val id = cursor.getLong(idColumn)
                val name = cursor.getString(nameColumn)
                if (name.endsWith(".txt")) {
                    val uri = ContentUris.withAppendedId(
                        MediaStore.Downloads.getContentUri(MediaStore.VOLUME_EXTERNAL_PRIMARY),
                        id,
                    )
                    logs += mapOf(
                        "name" to name,
                        "path" to uri.toString(),
                        "displayPath" to "${Environment.DIRECTORY_DOWNLOADS}/$DIRECTORY_NAME",
                        "id" to uri.toString(),
                    )
                }
            }
        }
        return logs
    }

    private fun deleteLog(fileName: String): Boolean {
        if (Build.VERSION.SDK_INT <= Build.VERSION_CODES.P) {
            return File(legacyDirectory(), fileName).delete()
        }
        val collection = MediaStore.Downloads.getContentUri(MediaStore.VOLUME_EXTERNAL_PRIMARY)
        return contentResolver.delete(
            collection,
            "${MediaStore.Downloads.DISPLAY_NAME} = ? AND ${MediaStore.Downloads.RELATIVE_PATH} = ?",
            arrayOf(fileName, MEDIA_RELATIVE_PATH),
        ) > 0
    }

    private fun deleteAllLogs() {
        if (Build.VERSION.SDK_INT <= Build.VERSION_CODES.P) {
            legacyDirectory().listFiles()
                ?.filter { it.isFile && it.name.endsWith(".txt") }
                ?.forEach { it.delete() }
            return
        }
        val collection = MediaStore.Downloads.getContentUri(MediaStore.VOLUME_EXTERNAL_PRIMARY)
        contentResolver.delete(
            collection,
            "${MediaStore.Downloads.RELATIVE_PATH} = ?",
            arrayOf(MEDIA_RELATIVE_PATH),
        )
    }

    /** Buka installer Android untuk APK update yang sudah terunduh.
     *  Hasil: started | permission | not_found | no_installer | failed. */
    private fun installApk(path: String): String {
        val file = File(path)
        if (!file.exists() || file.length() == 0L) return "not_found"
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O &&
            !packageManager.canRequestPackageInstalls()
        ) {
            val settings = android.content.Intent(
                android.provider.Settings.ACTION_MANAGE_UNKNOWN_APP_SOURCES,
                android.net.Uri.parse("package:$packageName"),
            )
            startActivity(settings)
            return "permission"
        }
        val uri = try {
            androidx.core.content.FileProvider.getUriForFile(
                this,
                "$packageName.fileprovider",
                file,
            )
        } catch (error: IllegalArgumentException) {
            // Berkas di luar root FileProvider (bug lokasi lama).
            return "failed"
        }
        val intent = android.content.Intent(android.content.Intent.ACTION_VIEW).apply {
            setDataAndType(uri, "application/vnd.android.package-archive")
            addFlags(android.content.Intent.FLAG_GRANT_READ_URI_PERMISSION)
            addFlags(android.content.Intent.FLAG_ACTIVITY_NEW_TASK)
        }
        if (packageManager.resolveActivity(intent, 0) == null) {
            return "no_installer"
        }
        return try {
            startActivity(intent)
            "started"
        } catch (error: Exception) {
            "failed"
        }
    }
}
