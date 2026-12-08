# R8 rules for release builds; Flutter's Gradle plugin adds this file.

# ML Kit (face detection for auto reframe, subject segmentation for background
# removal) finds its component registrars by name from manifest meta-data and
# creates them with their no-argument constructors. R8 cannot see that use, so
# without these rules it strips the constructors and ML Kit never starts.
-keep class * implements com.google.firebase.components.ComponentRegistrar { <init>(); }
-keep class com.google.mlkit.**.*Registrar { <init>(); }
