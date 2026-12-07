import java.io.FileInputStream
import java.util.Properties

plugins {
    id("com.android.application")
    // The Flutter Gradle Plugin must be applied after the Android and Kotlin Gradle plugins.
    id("dev.flutter.flutter-gradle-plugin")
}

// android/key.properties: storeFile, storePassword, keyAlias, keyPassword.
val keystoreProperties: Properties? = rootProject.file("key.properties").takeIf { it.exists() }?.let { file ->
    Properties().apply { FileInputStream(file).use { load(it) } }
}

android {
    namespace = "jp.tsugiwa.tsugiwa_metro"
    compileSdk = flutter.compileSdkVersion
    ndkVersion = flutter.ndkVersion

    compileOptions {
        sourceCompatibility = JavaVersion.VERSION_17
        targetCompatibility = JavaVersion.VERSION_17
    }

    defaultConfig {
        // TODO: Specify your own unique Application ID (https://developer.android.com/studio/build/application-id.html).
        applicationId = "jp.tsugiwa.tsugiwa_metro"
        // You can update the following values to match your application needs.
        // For more information, see: https://flutter.dev/to/review-gradle-config.
        minSdk = flutter.minSdkVersion
        targetSdk = flutter.targetSdkVersion
        // Uses the version code from pubspec.yaml. When using split APKs, 1000 * ABI_VERSION
        // is added automatically by Flutter. (https://developer.android.com/studio/build/configure-apk-splits#configure-APK-versions)
        // You can force using the value of versionCode by specifying the `-P force-version-code-ignoring-abi=true`
        // flag during build.
        versionCode = flutter.versionCode
        versionName = flutter.versionName
    }

    signingConfigs {
        // The upload key: android/key.properties (never in git) names the
        // keystore file and its passwords. See docs/android_signing.md.
        if (keystoreProperties != null) {
            create("release") {
                keyAlias = keystoreProperties.getProperty("keyAlias")
                keyPassword = keystoreProperties.getProperty("keyPassword")
                storeFile = rootProject.file(keystoreProperties.getProperty("storeFile"))
                storePassword = keystoreProperties.getProperty("storePassword")
            }
        }
    }

    buildTypes {
        release {
            // No fallback to the debug key: without key.properties a release
            // build stops (see the task check below).
            signingConfig = signingConfigs.findByName("release")
        }
    }
}

// A release build signed with the debug key must never reach a store, so a
// release task without android/key.properties fails with a clear message.
gradle.taskGraph.whenReady {
    val release = allTasks.any {
        it.project == project && Regex("^(assemble|bundle|package|install)Release").containsMatchIn(it.name)
    }
    if (release && keystoreProperties == null) {
        throw GradleException(
            "Release signing is not set up: android/key.properties is missing. " +
                "Create the keystore and key.properties first (docs/android_signing.md)."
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
