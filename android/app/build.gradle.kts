import java.io.FileInputStream
import java.util.Properties

plugins {
    id("com.android.application")
    // The Flutter Gradle Plugin must be applied after the Android and Kotlin Gradle plugins.
    id("dev.flutter.flutter-gradle-plugin")
}

// Load release signing config from android/key.properties or DAYPULSE_* env vars.
val keystoreProperties = Properties()
val keystorePropertiesFile = rootProject.file("key.properties")
if (keystorePropertiesFile.exists()) {
    FileInputStream(keystorePropertiesFile).use { keystoreProperties.load(it) }
}

fun signingProp(propName: String, envName: String): String? {
    val fromFile = keystoreProperties.getProperty(propName)?.trim()
    if (!fromFile.isNullOrEmpty()) return fromFile
    val fromEnv = System.getenv(envName)?.trim()
    return if (!fromEnv.isNullOrEmpty()) fromEnv else null
}

val releaseStoreFilePath = signingProp("storeFile", "DAYPULSE_STORE_FILE")
val releaseStorePassword = signingProp("storePassword", "DAYPULSE_STORE_PASSWORD")
val releaseKeyAlias = signingProp("keyAlias", "DAYPULSE_KEY_ALIAS")
val releaseKeyPassword = signingProp("keyPassword", "DAYPULSE_KEY_PASSWORD")
val releaseStoreFile = releaseStoreFilePath?.let { rootProject.file(it) }

val missingSigningItems = buildList {
    if (releaseStoreFilePath == null) add("storeFile / DAYPULSE_STORE_FILE")
    else if (releaseStoreFile == null || !releaseStoreFile.exists()) {
        add("storeFile does not exist ($releaseStoreFilePath)")
    }
    if (releaseStorePassword == null) add("storePassword / DAYPULSE_STORE_PASSWORD")
    if (releaseKeyAlias == null) add("keyAlias / DAYPULSE_KEY_ALIAS")
    if (releaseKeyPassword == null) add("keyPassword / DAYPULSE_KEY_PASSWORD")
}
val hasReleaseSigning = missingSigningItems.isEmpty()

android {
    namespace = "io.github.wuyehaixww.daypulse"
    compileSdk = flutter.compileSdkVersion
    ndkVersion = flutter.ndkVersion

    compileOptions {
        sourceCompatibility = JavaVersion.VERSION_17
        targetCompatibility = JavaVersion.VERSION_17
    }

    defaultConfig {
        applicationId = "io.github.wuyehaixww.daypulse"
        minSdk = flutter.minSdkVersion
        targetSdk = flutter.targetSdkVersion
        versionCode = flutter.versionCode
        versionName = flutter.versionName
    }

    signingConfigs {
        if (hasReleaseSigning) {
            create("release") {
                storeFile = releaseStoreFile
                storePassword = releaseStorePassword
                keyAlias = releaseKeyAlias
                keyPassword = releaseKeyPassword
            }
        }
    }

    buildTypes {
        release {
            // Never silently fall back to debug signing for release builds.
            if (hasReleaseSigning) {
                signingConfig = signingConfigs.getByName("release")
            }
        }
    }
}

gradle.taskGraph.whenReady {
    val invokesRelease = allTasks.any { task ->
        task.project == project &&
            (task.name.contains("assembleRelease", ignoreCase = true) ||
                task.name.contains("bundleRelease", ignoreCase = true) ||
                task.name.contains("packageRelease", ignoreCase = true) ||
                task.name.contains("validateSigningRelease", ignoreCase = true))
    }
    if (invokesRelease && !hasReleaseSigning) {
        throw GradleException(
            "Missing release signing configuration for DayPulse. " +
                "Provide android/key.properties (see android/key.properties.example) " +
                "or set DAYPULSE_STORE_FILE / DAYPULSE_STORE_PASSWORD / DAYPULSE_KEY_ALIAS / DAYPULSE_KEY_PASSWORD. " +
                "Issues: ${missingSigningItems.joinToString(", ")}"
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
