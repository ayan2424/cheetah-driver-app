# R8 keep rules for the release build (minify + shrinkResources).
# Conservative on purpose: a buyer build that shrinks a little less
# is far better than one that crashes on a rider's phone. Plugins
# that ship their own consumer rules (Firebase, ML Kit via
# mobile_scanner, Jetpack) are also kept explicitly where a
# reflection/manifest/JNI name lookup could break.

# Flutter embedding entry points (referenced from native + manifest).
-keep class io.flutter.app.** { *; }
-keep class io.flutter.plugin.** { *; }
-keep class io.flutter.util.** { *; }
-keep class io.flutter.view.** { *; }
-keep class io.flutter.** { *; }
-keep class io.flutter.plugins.** { *; }

# Firebase Cloud Messaging: service + receiver names come from the
# merged manifest and Google Play services reflection.
-keep class com.google.firebase.** { *; }
-keep class com.google.android.gms.** { *; }

# ML Kit barcode scanning (mobile_scanner also ships these as
# consumer rules; repeated here so a plugin change cannot silently
# drop them).
-keep class com.google.mlkit.** { *; }
-keep class com.google.android.libraries.barhopper.** { *; }

# flutter_secure_storage ships no consumer rules; its cipher
# selection uses an enum, so keep the package and enum members.
-keep class com.it_nomads.fluttersecurestorage.** { *; }
-keepclassmembers class * extends java.lang.Enum {
    <fields>;
    public static **[] values();
    public static ** valueOf(java.lang.String);
}

# Geolocator foreground service is started by class name from the
# manifest / notification intent.
-keep class com.baseflow.geolocator.** { *; }

# Optional plugin dependencies reference classes that are not on the
# release classpath (other platforms / optional integrations). R8
# treats those as errors by default; they are not used at runtime.
-dontwarn **
