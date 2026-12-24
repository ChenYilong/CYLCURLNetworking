plugins {
    id("com.android.library")
    id("org.jetbrains.kotlin.android")
    id("maven-publish")
}

group = "io.github.chenyilong"
version = "1.101.2"

android {
    namespace = "com.chenyilong.cylnetworking"
    compileSdk = 35
    defaultConfig {
        minSdk = 24 // The same as the Cronet and libcurl engines, so an app can switch between all three.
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

val okhttpVersion = "5.3.2"
val junitVersion = "4.13.2"

dependencies {
    // The default engine. Exposed so an app can pass its own OkHttpClient to CYLOkHttpEngine.
    api("com.squareup.okhttp3:okhttp:$okhttpVersion")
    testImplementation("junit:junit:$junitVersion")
    testImplementation("com.squareup.okhttp3:mockwebserver3:$okhttpVersion")
}

publishing {
    publications {
        register<MavenPublication>("release") {
            artifactId = "cyl-curl-networking"
            pom {
                name.set("cyl-curl-networking")
                description.set("An OkHttp-style client whose network engine is OkHttp (default), libcurl or Cronet.")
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

// Locked versions are committed in gradle.lockfile; refresh with `--write-locks`.
dependencyLocking { lockAllConfigurations() }
