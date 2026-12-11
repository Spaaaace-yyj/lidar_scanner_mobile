import java.util.Properties

plugins {
    id("com.android.application")
    id("kotlin-android")
    id("dev.flutter.flutter-gradle-plugin")
}
val keyProperties = Properties()
val keyFile = rootProject.file("key.properties")
if (keyFile.exists()) keyFile.inputStream().use { keyProperties.load(it) }
android {
    namespace = "com.spaaaace.lidar_scanner_mobile"
    compileSdk = 36
    compileOptions {
        sourceCompatibility = JavaVersion.VERSION_17
        targetCompatibility = JavaVersion.VERSION_17
    }
    kotlinOptions { jvmTarget = "17" }
    defaultConfig {
        applicationId = "com.spaaaace.lidar_scanner_mobile"
        minSdk = 26
        targetSdk = 36
        versionCode = flutter.versionCode
        versionName = flutter.versionName
    }
    signingConfigs {
        if (keyFile.exists()) create("production") {
            keyAlias = keyProperties["keyAlias"] as String
            keyPassword = keyProperties["keyPassword"] as String
            storeFile = file(keyProperties["storeFile"] as String)
            storePassword = keyProperties["storePassword"] as String
        }
    }
    buildTypes {
        release {
            // Local/CI test APKs use the debug key unless an explicit production keystore exists.
            signingConfig = signingConfigs.getByName(if (keyFile.exists()) "production" else "debug")
        }
    }
    testOptions { unitTests.isReturnDefaultValues = true }
}
flutter { source = "../.." }
dependencies { testImplementation("junit:junit:4.13.2"); testImplementation("org.json:json:20240303") }
