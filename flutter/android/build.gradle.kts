group = "ai.kodif.chat.flutter"
version = "0.1.1"

buildscript {
    val kotlinVersion = "2.4.20"
    repositories {
        google()
        mavenCentral()
    }

    dependencies {
        classpath("com.android.tools.build:gradle:9.3.1")
        classpath("org.jetbrains.kotlin:kotlin-gradle-plugin:$kotlinVersion")
    }
}

// The Kodif Chat Android SDK is published on JitPack. The app resolves the plugin's dependencies from its own
// repositories, so JitPack is added to every project of the app's build, limited to the SDK's group.
rootProject.allprojects {
    repositories {
        maven("https://jitpack.io") {
            content { includeGroup("com.github.InvisibleCommerce") }
        }
    }
}

plugins {
    id("com.android.library")
}

android {
    namespace = "ai.kodif.chat.flutter"

    compileSdk = 36

    compileOptions {
        sourceCompatibility = JavaVersion.VERSION_17
        targetCompatibility = JavaVersion.VERSION_17
    }

    sourceSets {
        getByName("main") {
            java.srcDirs("src/main/kotlin")
        }
    }

    defaultConfig {
        minSdk = 24
    }
}

kotlin {
    compilerOptions {
        jvmTarget = org.jetbrains.kotlin.gradle.dsl.JvmTarget.JVM_17
    }
}

dependencies {
    implementation("com.github.InvisibleCommerce:kodif-chat-mobile-sdk:0.2.0")
    implementation("org.jetbrains.kotlinx:kotlinx-coroutines-android:1.10.2")
}
