plugins {
    id("com.android.library")
    id("org.jetbrains.kotlin.android")
    id("maven-publish")
}

group = "io.github.chenyilong"
version = "0.3.0"

android {
    namespace = "com.chenyilong.cylnetworking.curl"
    compileSdk = 35
    ndkVersion = "27.2.12479018"
    defaultConfig {
        minSdk = 24
        // The ABIs of Binaries/android/libcurl (scripts/build-libcurl-android.sh).
        ndk { abiFilters += listOf("arm64-v8a", "armeabi-v7a", "x86_64", "x86") }
    }
    externalNativeBuild {
        cmake { path = file("src/main/cpp/CMakeLists.txt"); version = "3.22.1" }
    }
    compileOptions {
        sourceCompatibility = JavaVersion.VERSION_17
        targetCompatibility = JavaVersion.VERSION_17
    }
    publishing {
        singleVariant("release") { withSourcesJar(); withJavadocJar() }
    }
    testOptions.unitTests.all { test ->
        // The JNI library built for this computer by scripts/verify-android/curl-host.sh; without it the
        // request tests are skipped and only the parsing tests run.
        providers.gradleProperty("cylCurlHostLib").orNull?.let { test.systemProperty("java.library.path", it) }
    }
}

kotlin { compilerOptions { jvmTarget.set(org.jetbrains.kotlin.gradle.dsl.JvmTarget.JVM_17) } }

val junitVersion = "4.13.2"
val okhttpVersion = "5.3.2"

dependencies {
    api(project(":cylnetworking"))
    testImplementation("junit:junit:$junitVersion")
    testImplementation("com.squareup.okhttp3:mockwebserver3:$okhttpVersion")
    testImplementation("com.squareup.okhttp3:okhttp-tls:$okhttpVersion")
}

publishing {
    publications {
        register<MavenPublication>("release") {
            artifactId = "cyl-curl-networking-engine-curl"
            pom {
                name.set("cyl-curl-networking-engine-curl")
                description.set("libcurl (OpenSSL, nghttp2) as the network engine of cyl-curl-networking.")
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
