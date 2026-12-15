plugins {
    id("com.android.library")
    id("org.jetbrains.kotlin.android")
    id("maven-publish")
}

group = "com.chenyilong"
version = "0.2.0"

android {
    namespace = "com.chenyilong.cyllocalproxy"
    compileSdk = 35
    defaultConfig {
        minSdk = 21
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

val webkitVersion = "1.12.1"
val junitVersion = "4.13.2"

dependencies {
    // ProxyController (WebView proxy override). Only CYLLocalProxyWebView uses it; the proxy itself is plain JVM code.
    implementation("androidx.webkit:webkit:$webkitVersion")
    testImplementation("junit:junit:$junitVersion")
}

publishing {
    publications {
        register<MavenPublication>("release") {
            artifactId = "cyllocalproxy"
            afterEvaluate { from(components["release"]) }
        }
    }
    repositories {
        maven { name = "repo"; url = uri("${rootDir}/../Binaries/android/maven") }
    }
}

// Locked versions are committed in gradle.lockfile; refresh with `--write-locks`.
dependencyLocking { lockAllConfigurations() }
