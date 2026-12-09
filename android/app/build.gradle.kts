import java.io.FileInputStream
import java.util.Properties

plugins {
    id("com.android.application")
    // The Flutter Gradle Plugin must be applied after the Android and Kotlin Gradle plugins.
    id("dev.flutter.flutter-gradle-plugin")
    id("com.google.gms.google-services")
}

// Release signing: credentials live only in android/key.properties (git-ignored),
// never in this file. See android/key.properties.example for the expected keys.
val keystorePropertiesFile = rootProject.file("key.properties")
val keystoreProperties = Properties()
val hasReleaseKeystore = keystorePropertiesFile.exists()
if (hasReleaseKeystore) {
    FileInputStream(keystorePropertiesFile).use { keystoreProperties.load(it) }
}

android {
    namespace = "com.invoicenaija.invoicenaija_mobile"
    compileSdk = 36
    ndkVersion = flutter.ndkVersion

    compileOptions {
        isCoreLibraryDesugaringEnabled = true
        sourceCompatibility = JavaVersion.VERSION_17
        targetCompatibility = JavaVersion.VERSION_17
    }

    defaultConfig {
        // Production application ID. Do not change: it identifies the app on Google Play.
        applicationId = "com.invoicenaija.invoicenaija_mobile"
        minSdk = maxOf(flutter.minSdkVersion, 24)
        // Google Play requires API 36 for new apps and updates from 31 Aug 2026.
        // Pinned so a Flutter upgrade cannot change it silently.
        targetSdk = 36
        multiDexEnabled = true
        // Taken from `version:` in pubspec.yaml (build-name+build-number).
        versionCode = flutter.versionCode
        versionName = flutter.versionName
    }

    flavorDimensions += "distribution"
    productFlavors {
        // Google Play build. Keeps the production application ID.
        create("play") {
            dimension = "distribution"
        }
        // APK distributed outside Google Play (Paystack checkout).
        // Separate application ID so it never conflicts with the Play-signed install.
        create("direct") {
            dimension = "distribution"
            applicationIdSuffix = ".direct"
        }
    }

    signingConfigs {
        if (hasReleaseKeystore) {
            create("release") {
                keyAlias = keystoreProperties.getProperty("keyAlias")
                keyPassword = keystoreProperties.getProperty("keyPassword")
                storeFile = keystoreProperties.getProperty("storeFile")?.let { file(it) }
                storePassword = keystoreProperties.getProperty("storePassword")
            }
        }
    }

    buildTypes {
        release {
            // Never sign release builds with the debug key. Without key.properties
            // release builds stop with an error (see taskGraph check below).
            signingConfig = if (hasReleaseKeystore) signingConfigs.getByName("release") else null
            isMinifyEnabled = true
            isShrinkResources = true
            proguardFiles(
                getDefaultProguardFile("proguard-android-optimize.txt"),
                "proguard-rules.pro"
            )
        }
    }
}

// Fail fast instead of producing an unsigned release bundle/APK, which Google Play
// rejects ("All uploaded bundles must be signed"). Debug builds are unaffected.
gradle.taskGraph.whenReady {
    val releaseTask = allTasks.any {
        it.project == project && Regex("^(bundle|assemble)\\w*Release$").matches(it.name)
    }
    if (!releaseTask) return@whenReady
    if (!hasReleaseKeystore) {
        throw GradleException(
            "InvoiceNaija: android/key.properties not found, so this release build cannot be signed. " +
                "Create the upload keystore and android/key.properties (see android/key.properties.example)."
        )
    }
    val missing = listOf("storeFile", "storePassword", "keyAlias", "keyPassword")
        .filter { keystoreProperties.getProperty(it).isNullOrBlank() }
    if (missing.isNotEmpty()) {
        throw GradleException("InvoiceNaija: android/key.properties is missing: ${missing.joinToString()}")
    }
    val store = file(keystoreProperties.getProperty("storeFile"))
    if (!store.exists()) {
        throw GradleException("InvoiceNaija: keystore not found at the storeFile path in android/key.properties.")
    }
}

// Allow `direct` APK flavour builds to succeed even before a separate
// `src/direct/google-services.json` is registered in Firebase Console.
tasks.configureEach {
    if (name.startsWith("processDirect") &&
        name.endsWith("GoogleServices") &&
        !file("src/direct/google-services.json").exists() &&
        !file("google-services.json").exists()
    ) {
        enabled = false
    }
}

dependencies {
    coreLibraryDesugaring("com.android.tools:desugar_jdk_libs:2.1.4")
}

kotlin {
    compilerOptions {
        jvmTarget = org.jetbrains.kotlin.gradle.dsl.JvmTarget.JVM_17
    }
}

flutter {
    source = "../.."
}
