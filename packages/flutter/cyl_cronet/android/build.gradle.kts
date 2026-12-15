group = "com.chenyilong.cyl_cronet"
version = "0.1.0"

// com.chenyilong:cylcronet and its Cronet dependencies live in a static Maven repository inside
// https://github.com/ChenYilong/CYLCURLNetworking (Binaries/android/maven). Use the checkout when this plugin is
// inside it, otherwise the same files over raw.githubusercontent.com. Override with -PcylCronetMavenUrl=... .
val cylCronetMavenUrl: Any =
    (findProperty("cylCronetMavenUrl") as String?)
        ?: file("../../../../Binaries/android/maven").takeIf { it.isDirectory }
        ?: "https://raw.githubusercontent.com/ChenYilong/CYLCURLNetworking/claude/focused-hypatia-nx219r/Binaries/android/maven"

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

// The app resolves this plugin's dependencies with its own repositories, so add the repository to every project.
rootProject.allprojects {
    repositories {
        google()
        mavenCentral()
        maven { url = uri(cylCronetMavenUrl) }
    }
}

plugins {
    id("com.android.library")
}

android {
    namespace = "com.chenyilong.cyl_cronet"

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
    val cylCronetVersion = "0.1.0"
    implementation("com.chenyilong:cylcronet:$cylCronetVersion")
}
