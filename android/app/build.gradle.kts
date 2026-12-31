import java.util.Properties

plugins {
    id("com.android.application")
    // The Flutter Gradle Plugin must be applied after the Android and Kotlin Gradle plugins.
    id("dev.flutter.flutter-gradle-plugin")
}

// The release key is never in the repository (docs/releasing.md). A properties file names it: the one
// BRAWNO_KEY_PROPERTIES points at, or android/key.properties, which git ignores.
val namedKeyFile = System.getenv("BRAWNO_KEY_PROPERTIES")?.takeIf { it.isNotEmpty() }
val keyFile = namedKeyFile?.let { File(it) } ?: rootProject.file("key.properties")
if (namedKeyFile != null && !keyFile.isFile) {
    throw GradleException("BRAWNO_KEY_PROPERTIES is set, but there is no file there: $keyFile")
}
val releaseKey = keyFile.takeIf { it.isFile }?.let { file -> Properties().apply { file.inputStream().use(::load) } }

android {
    namespace = "app.brawno"
    compileSdk = 36
    ndkVersion = flutter.ndkVersion

    compileOptions {
        // flutter_local_notifications needs this.
        isCoreLibraryDesugaringEnabled = true
        sourceCompatibility = JavaVersion.VERSION_17
        targetCompatibility = JavaVersion.VERSION_17
    }

    defaultConfig {
        applicationId = "app.brawno"
        minSdk = 31
        targetSdk = flutter.targetSdkVersion
        versionCode = flutter.versionCode
        versionName = flutter.versionName
    }

    signingConfigs {
        if (releaseKey != null) {
            create("release") {
                fun value(name: String) =
                    releaseKey.getProperty(name) ?: throw GradleException("$keyFile has no $name")
                // A relative path is from the properties file's folder.
                storeFile = keyFile.absoluteFile.parentFile.resolve(value("storeFile"))
                storePassword = value("storePassword")
                keyAlias = value("keyAlias")
                keyPassword = value("keyPassword")
            }
        }
    }

    // People download the APK itself, so its libraries are compressed: less to download, for some more room on
    // the phone, where Android unpacks them.
    packaging.jniLibs.useLegacyPackaging = true

    buildTypes {
        release {
            // Without the key, a build for your own phone is signed with the debug key.
            signingConfig = signingConfigs.getByName(if (releaseKey != null) "release" else "debug")
            proguardFiles(getDefaultProguardFile("proguard-android-optimize.txt"), "proguard-rules.pro")
        }
    }
}

// The app is built for 64-bit ARM only. Some plugins bring libraries for other processors too, which
// would let it install on a phone where it cannot start.
androidComponents {
    onVariants(selector().withBuildType("release")) { variant ->
        variant.packaging.jniLibs.excludes.addAll("**/armeabi-v7a/**", "**/x86/**", "**/x86_64/**")
    }
}

gradle.taskGraph.whenReady {
    val release = allTasks.any { it.project == project && it.name.endsWith("Release") }
    if (release && releaseKey == null) {
        if (System.getenv("BRAWNO_REQUIRE_RELEASE_KEY") == "true") {
            throw GradleException("There is no release key, and a release may not be signed with the debug key.")
        }
        // Flutter runs Gradle quietly, which hides warnings but not errors.
        logger.error(
            "WARNING: no release key. This build is signed with the DEBUG key. It is for your own phone only: " +
                "do not share or publish it. See docs/releasing.md.",
        )
    }
}

kotlin {
    compilerOptions {
        jvmTarget = org.jetbrains.kotlin.gradle.dsl.JvmTarget.JVM_17
    }
}

flutter {
    source = "../.."
}

// Google sign-in, only in a build that is given the online part.
apply(from = "online.gradle")

dependencies {
    implementation(files("libs/exercise-player.aar"))
    coreLibraryDesugaring("com.android.tools:desugar_jdk_libs:2.1.4")
    // The player reads JSON with Android's own org.json, which unit tests do not have.
    testImplementation("junit:junit:4.13.2")
    testImplementation("org.json:json:20240303")
}
