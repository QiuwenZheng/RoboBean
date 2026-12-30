// 自主性测试用的假应用（设计文档第 13 节）。单独一个工程，不参与机手包豆的构建。
plugins {
    id("com.android.application") version "9.1.0"
    id("org.jetbrains.kotlin.android") version "2.4.0"
}

layout.buildDirectory = file("../../build/testapp")

android {
    namespace = "io.github.qiuwenzheng.testapp"
    compileSdk = 36

    compileOptions {
        sourceCompatibility = JavaVersion.VERSION_17
        targetCompatibility = JavaVersion.VERSION_17
    }

    defaultConfig {
        minSdk = 30
        // 35 起内容会铺到状态栏下面，36 起不再调用 onBackPressed()，这里都用不着。
        targetSdk = 34
    }
}

kotlin {
    compilerOptions {
        jvmTarget = org.jetbrains.kotlin.gradle.dsl.JvmTarget.JVM_17
    }
}
