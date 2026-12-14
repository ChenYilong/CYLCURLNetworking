plugins {
    id("com.android.library")
    id("org.jetbrains.kotlin.android")
    id("maven-publish")
}

group = "com.chenyilong"
version = "0.1.0"

android {
    namespace = "com.chenyilong.cylcronet"
    compileSdk = 35
    defaultConfig {
        minSdk = 24 // Cronet 500.1.0 (Chromium 155) declares minSdk 24.
        consumerProguardFiles("consumer-rules.pro")
    }
    compileOptions {
        sourceCompatibility = JavaVersion.VERSION_17
        targetCompatibility = JavaVersion.VERSION_17
    }
    publishing {
        singleVariant("release") { withSourcesJar() }
    }
}

kotlin { compilerOptions { jvmTarget.set(org.jetbrains.kotlin.gradle.dsl.JvmTarget.JVM_17) } }

val cronetVersion = "500.1.0"
val junitVersion = "4.13.2"

dependencies {
    // Official Cronet with its native library (Chromium 155.0.8059.16), mirrored in Binaries/android/maven.
    api("org.chromium.net:cronet-embedded:$cronetVersion")
    testImplementation("junit:junit:$junitVersion")
}

publishing {
    publications {
        register<MavenPublication>("release") {
            artifactId = "cylcronet"
            afterEvaluate { from(components["release"]) }
        }
    }
    repositories {
        // Published into this repository's Maven directory, next to the Cronet mirror.
        maven { name = "repo"; url = uri("${rootDir}/../Binaries/android/maven") }
    }
}

// Locked versions are committed in gradle.lockfile; refresh with `--write-locks`.
dependencyLocking { lockAllConfigurations() }
