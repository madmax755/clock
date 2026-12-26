import java.util.Properties

plugins {
    id("com.android.application")
    id("dev.flutter.flutter-gradle-plugin")
}

// CI or a local developer can supply the ignored android/key.properties file.
// An incomplete signing configuration must fail instead of yielding a debug build.
val signingFile = rootProject.file("key.properties")
val signingProperties = Properties()
if (signingFile.isFile) {
    signingFile.inputStream().use { signingProperties.load(it) }
    for (key in listOf("storeFile", "storePassword", "keyAlias", "keyPassword")) {
        require(!signingProperties.getProperty(key).isNullOrBlank()) {
            "Missing $key in android/key.properties"
        }
    }
}

android {
    namespace = "com.maxkendall.daybreak"
    compileSdk = maxOf(37, flutter.compileSdkVersion)
    ndkVersion = flutter.ndkVersion

    // Only the direct-download release APK includes the optional Device
    // Admin receiver. Normal builds (including the Play bundle) omit it.
    val direct = providers.environmentVariable("DAYBREAK_DIRECT_APK").orNull == "true" &&
        gradle.startParameter.taskNames.map { it.substringAfterLast(':') } == listOf("assembleRelease")
    sourceSets.getByName("main").java.srcDir(
        if (direct) "src/direct/kotlin" else "src/standard/kotlin"
    )
    if (direct) {
        sourceSets.getByName("release").manifest.srcFile("src/direct/AndroidManifest.xml")
        sourceSets.getByName("main").res.srcDir("src/direct/res")
    }

    compileOptions {
        sourceCompatibility = JavaVersion.VERSION_17
        targetCompatibility = JavaVersion.VERSION_17
    }

    defaultConfig {
        applicationId = "com.maxkendall.daybreak"
        minSdk = 29
        targetSdk = flutter.targetSdkVersion
        versionCode = flutter.versionCode
        versionName = flutter.versionName
    }

    signingConfigs {
        if (signingFile.isFile) {
            create("release") {
                storeFile = rootProject.file(signingProperties.getProperty("storeFile"))
                storePassword = signingProperties.getProperty("storePassword")
                keyAlias = signingProperties.getProperty("keyAlias")
                keyPassword = signingProperties.getProperty("keyPassword")
            }
        }
    }

    buildTypes {
        release {
            signingConfig = signingConfigs.getByName(if (signingFile.isFile) "release" else "debug")
        }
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

dependencies {
    testImplementation("junit:junit:4.13.2")
    testImplementation("org.json:json:20250517")
}
