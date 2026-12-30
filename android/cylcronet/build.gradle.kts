plugins {
    id("com.android.library")
    id("org.jetbrains.kotlin.android")
    id("maven-publish")
}

group = "io.github.chenyilong"
version = "1.101.2"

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
        singleVariant("release") { withSourcesJar(); withJavadocJar() }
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
            artifactId = "cyl-curl-networking-cronet"
            pom {
                name.set("cyl-curl-networking-cronet")
                description.set(
                    "Cronet with IP direct connection (HTTPDNS) that keeps SNI and certificate checks " +
                        "on the host name.")
                url.set("https://github.com/ChenYilong/CYLCURLNetworking")
                licenses { license { name.set("MIT"); url.set("https://opensource.org/licenses/MIT") } }
                developers { developer { id.set("ChenYilong"); name.set("ChenYilong") } }
                scm {
                    url.set("https://github.com/ChenYilong/CYLCURLNetworking")
                    connection.set("scm:git:https://github.com/ChenYilong/CYLCURLNetworking.git")
                }
            }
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
