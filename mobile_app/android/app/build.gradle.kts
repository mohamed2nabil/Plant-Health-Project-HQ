plugins {
    id("com.android.application")
    id("dev.flutter.flutter-gradle-plugin")
}

android {
    namespace = "com.example.multi_crop_disease_detector"
    compileSdk = flutter.compileSdkVersion
    ndkVersion = flutter.ndkVersion

    compileOptions {
        sourceCompatibility = JavaVersion.VERSION_17
        targetCompatibility = JavaVersion.VERSION_17
    }

    defaultConfig {
        // TODO: Specify your own unique Application ID (https://developer.android.com/studio/build/application-id.html).
        applicationId = "com.example.multi_crop_disease_detector"
        // You can update the following values to match your application needs.
        // For more information, see: https://flutter.dev/to/review-gradle-config.
        minSdk = flutter.minSdkVersion
        targetSdk = flutter.targetSdkVersion
        versionCode = flutter.versionCode
        versionName = flutter.versionName
    }

    val releaseKeystore = providers.environmentVariable("PLANT_HEALTH_RELEASE_KEYSTORE").orNull
    val releasePassword = providers.environmentVariable("PLANT_HEALTH_RELEASE_STORE_PASSWORD").orNull
    val releaseSigning = releaseKeystore?.let { keystore ->
        signingConfigs.create("plantHealthRelease") {
            storeFile = file(keystore)
            storePassword = requireNotNull(releasePassword) { "Release signing password is missing." }
            keyAlias = "plant-health-release"
            keyPassword = storePassword
            storeType = "PKCS12"
        }
    }
    buildTypes {
        release {
            signingConfig = releaseSigning
        }
    }
}

flutter {
    source = "../.."
}
