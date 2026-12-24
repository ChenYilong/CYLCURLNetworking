plugins {
    id("com.android.library")
    id("org.jetbrains.kotlin.android")
    id("maven-publish")
}

group = "io.github.chenyilong"
version = "1.101.2"

android {
    namespace = "com.chenyilong.cylnetworking.cronet"
    compileSdk = 35
    defaultConfig {
        minSdk = 24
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

dependencies {
    api(project(":cylnetworking"))
    // CYLCronet builds the engine (start, host mappings); this module only sends requests on it.
    api(project(":cylcronet"))
}

publishing {
    publications {
        register<MavenPublication>("release") {
            artifactId = "cyl-curl-networking-engine-cronet"
            pom {
                name.set("cyl-curl-networking-engine-cronet")
                description.set("Cronet as the network engine of cyl-curl-networking.")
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
        maven { name = "repo"; url = uri("${rootDir}/../Binaries/android/maven") }
    }
}

dependencyLocking { lockAllConfigurations() }
