# PlayerViewFactory sets the backdrop colours by field name.
-keepclassmembers class app.talktofit.exerciseplayer.ExerciseTheme { <fields>; }
# PlayerViewFactory moves the player's camera, reached by field names.
-keep class app.talktofit.exerciseplayer.ExercisePlayerView { app.talktofit.exerciseplayer.Stage stage; }
-keep class app.talktofit.exerciseplayer.Stage { app.talktofit.exerciseplayer.Playback playback; }
-keep class app.talktofit.exerciseplayer.Playback { app.talktofit.exerciseplayer.Camera camera; }
-keep class app.talktofit.exerciseplayer.Camera { app.talktofit.exerciseplayer.Camera$View view; app.talktofit.exerciseplayer.Camera$View first; app.talktofit.exerciseplayer.Camera$View overview; java.util.List bounds; boolean close; }
-keep class app.talktofit.exerciseplayer.Camera$View { float x; float y; float z; float zoom; }
# flutter_local_notifications reads the scheduled rest alert back by reflection.
-keepattributes Signature
-keep class com.dexterous.** { *; }
-keep,allowobfuscation,allowshrinking class com.google.gson.reflect.TypeToken
-keep,allowobfuscation,allowshrinking class * extends com.google.gson.reflect.TypeToken
# Credential Manager finds Google's provider by reflection.
-if class androidx.credentials.CredentialManager
-keep class androidx.credentials.playservices.** { *; }
