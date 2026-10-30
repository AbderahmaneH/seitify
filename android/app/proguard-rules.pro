# youtubedl-android parses yt-dlp output with Jackson, unpacks python and ffmpeg with
# Commons Compress and updates yt-dlp with Commons IO. They use reflection, so R8 must
# not rename them. Without these the release build crashes on launch or never updates.
-keep class com.yausername.** { *; }
-keep class org.apache.commons.compress.archivers.zip.** { *; }
-keep class org.apache.commons.io.** { *; }
-keep class com.fasterxml.jackson.** { *; }
-dontwarn com.fasterxml.jackson.**
-dontwarn org.apache.commons.compress.**
-dontwarn org.apache.commons.io.**
