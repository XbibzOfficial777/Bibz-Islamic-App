# QuranX release (R8) keep rules.
# Flutter embedding + plugin registrant dipanggil via refleksi native.
-keep class io.flutter.** { *; }
-keep class com.all.bibz.** { *; }
# flutter_local_notifications: receiver + model terjadwal via Gson/refleksi.
-keep class com.dexterous.** { *; }
-keep class com.google.gson.** { *; }
-dontwarn com.dexterous.**
# just_audio / ExoPlayer service.
-keep class androidx.media3.** { *; }
-dontwarn androidx.media3.**

# Flutter deferred components reference Play Core optionally (not bundled).
-dontwarn com.google.android.play.core.**
