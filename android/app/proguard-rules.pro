# PlayerViewFactory sets the backdrop colours by field name.
-keepclassmembers class app.talktofit.exerciseplayer.ExerciseTheme { <fields>; }
# flutter_local_notifications reads the scheduled rest alert back by reflection.
-keepattributes Signature
-keep class com.dexterous.** { *; }
-keep,allowobfuscation,allowshrinking class com.google.gson.reflect.TypeToken
-keep,allowobfuscation,allowshrinking class * extends com.google.gson.reflect.TypeToken
