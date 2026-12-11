import java.util.Properties

plugins {
    id("com.android.application")
    // Flutter Gradle 插件必须在 Android 和 Kotlin 的 Gradle 插件之后应用。
    id("dev.flutter.flutter-gradle-plugin")
}

// release 签名从 android/key.properties 读取（这个文件不提交）。
// 没有它时 release 构建退回 debug 密钥，这样本地和 CI 都能照常构建。
val keystoreProperties = Properties().apply {
    val file = rootProject.file("key.properties")
    if (file.exists()) file.inputStream().use { load(it) }
}

android {
    namespace = "io.github.qiuwenzheng.robobean"
    compileSdk = flutter.compileSdkVersion
    ndkVersion = flutter.ndkVersion

    compileOptions {
        sourceCompatibility = JavaVersion.VERSION_17
        targetCompatibility = JavaVersion.VERSION_17
    }

    defaultConfig {
        applicationId = "io.github.qiuwenzheng.robobean"
        // AccessibilityService.takeScreenshot() 从 API 30 开始才有。
        minSdk = 30
        targetSdk = flutter.targetSdkVersion
        // 使用 pubspec.yaml 里的版本号。按 ABI 拆分 APK 时，Flutter 会自动加上 1000 * ABI_VERSION
        // （https://developer.android.com/studio/build/configure-apk-splits#configure-APK-versions）。
        // 构建时加上 `-P force-version-code-ignoring-abi=true` 参数，可以强制使用 versionCode 的原值。
        versionCode = flutter.versionCode
        versionName = flutter.versionName
    }

    signingConfigs {
        if (keystoreProperties.isNotEmpty()) {
            create("release") {
                keyAlias = keystoreProperties.getProperty("keyAlias")
                keyPassword = keystoreProperties.getProperty("keyPassword")
                storeFile = file(keystoreProperties.getProperty("storeFile"))
                storePassword = keystoreProperties.getProperty("storePassword")
            }
        }
    }

    buildTypes {
        release {
            signingConfig = signingConfigs.findByName("release") ?: signingConfigs.getByName("debug")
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
    // Pigeon 会把 @async 的宿主方法生成为 suspend 函数，所以需要协程库。
    implementation("org.jetbrains.kotlinx:kotlinx-coroutines-android:1.9.0")
}
