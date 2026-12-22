# Valey bundles only ML Kit's Latin text model. The plugin also references the
# Chinese, Devanagari, Japanese and Korean option classes, which aren't
# included, so R8 must not fail on them (they are never called).
-dontwarn com.google.mlkit.vision.text.chinese.**
-dontwarn com.google.mlkit.vision.text.devanagari.**
-dontwarn com.google.mlkit.vision.text.japanese.**
-dontwarn com.google.mlkit.vision.text.korean.**

# ML Kit finds its components by reflection. Without these, R8 removes parts it
# needs and text recognition throws in release builds, so card scanning fails.
-keep class com.google.mlkit.** { *; }
-keep class com.google.android.gms.internal.mlkit_** { *; }
