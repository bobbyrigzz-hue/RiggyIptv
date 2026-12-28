# RiggyIPTV release shrinking rules.
# The app uses no reflection of its own. Media3, Coil and Compose ship their own consumer rules.

# Strip debug/verbose/info logging from release builds (defence in depth: the app doesn't log URLs).
-assumenosideeffects class android.util.Log {
    public static int v(...);
    public static int d(...);
    public static int i(...);
}

# Keep readable stack traces in crash reports.
-keepattributes SourceFile,LineNumberTable
-renamesourcefileattribute SourceFile

# Media3's FFmpeg module (androidx.media3.decoder.ffmpeg): its native side looks these up by name.
-keepclasseswithmembernames class androidx.media3.decoder.ffmpeg.** {
    native <methods>;
}
-keep, includedescriptorclasses class androidx.media3.decoder.ffmpeg.FfmpegAudioDecoder {
    private java.nio.ByteBuffer growOutputBuffer(androidx.media3.decoder.SimpleDecoderOutputBuffer, int);
}
