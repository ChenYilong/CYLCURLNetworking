plugins {
    id("com.android.library")
    id("org.jetbrains.kotlin.android")
    id("maven-publish")
}

group = "io.github.chenyilong"
version = "1.101.2"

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
        singleVariant("release") { withSourcesJar(); withJavadocJar() }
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
            artifactId = "cyl-curl-networking-local-proxy"
            pom {
                name.set("cyl-curl-networking-local-proxy")
                description.set("Local CONNECT proxy for WebView HTTPDNS.")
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

// The CI log names each test and prints the whole exception of a failed one: it is all that is kept of a run.
tasks.withType<Test>().configureEach {
    testLogging {
        events("passed", "skipped", "failed")
        exceptionFormat = org.gradle.api.tasks.testing.logging.TestExceptionFormat.FULL
    }
}

// Locked versions are committed in gradle.lockfile; refresh with `--write-locks`.
dependencyLocking { lockAllConfigurations() }
