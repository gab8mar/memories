# Flutter & Rust FFI / JNA
-keep class com.sun.jna.** { *; }
-keep class net.java.dev.jna.** { *; }
-dontwarn com.sun.jna.**
-dontwarn net.java.dev.jna.**

# AndroidX Media3 (video_player)
-keep class androidx.media3.** { *; }
-dontwarn androidx.media3.**

# AndroidX ExifInterface & FileProvider
-keep class androidx.exifinterface.** { *; }
-keep class androidx.core.content.FileProvider { *; }

# Keep MainActivity and PhotoManager native hooks
-keep class com.gab8mar.memories.MainActivity { *; }
-keep class com.fluttercandies.photo_manager.** { *; }
-dontwarn com.fluttercandies.photo_manager.**
-keep class com.google.mlkit.** { *; }
-dontwarn com.google.mlkit.**
-keep class com.google.android.gms.tasks.** { *; }
