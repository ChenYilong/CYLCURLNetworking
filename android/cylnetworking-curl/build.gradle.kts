plugins {
    id("com.android.library")
    id("org.jetbrains.kotlin.android")
    id("maven-publish")
}

group = "io.github.chenyilong"
version = "1.101.2"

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

// The licence texts of what libcylcurl.so links in, as META-INF/licenses/cylcurl/ in the AAR's classes.jar.
val licenceResources = layout.buildDirectory.dir("generated/cylLicences")
// From the module's own folder: an app that includes this module as a subproject has another rootDir.
val licenceSources = projectDir.resolve("../../third-party-licenses")
val checkLicences = tasks.register("checkCylCurlLicences") {
    group = "verification"
    description = "Fails when a licence text of the libraries linked into libcylcurl.so is missing."
    doLast {
        val names = listOf("curl-COPYING", "curl-ISC.txt", "nghttp2-COPYING", "nghttp2-sfparse.txt", "nghttp3-COPYING",
            "ngtcp2-COPYING", "openssl-LICENSE.txt")
        val missing = names.filterNot { licenceSources.resolve(it).isFile }
        check(missing.isEmpty()) { "missing licence texts in $licenceSources: $missing" }
    }
}
val copyLicences = tasks.register<Copy>("copyCylCurlLicences") {
    group = "build"
    description = "Copies the licence texts of the bundled libraries into the AAR's resources."
    dependsOn(checkLicences)
    from(licenceSources)
    into(licenceResources.map { it.dir("META-INF/licenses/cylcurl") })
}
android.sourceSets.getByName("main").resources.srcDir(licenceResources)
tasks.named("preBuild") { dependsOn(copyLicences) }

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
                licenses {
                    license { name.set("MIT"); url.set("https://opensource.org/licenses/MIT") }
                    // Linked into libcylcurl.so.
                    license { name.set("curl"); url.set("https://curl.se/docs/copyright.html") }
                    license { name.set("ISC (curl inet_pton, inet_ntop)");
                        url.set("https://opensource.org/license/isc-license-txt") }
                    license { name.set("Apache-2.0 (OpenSSL)"); url.set("https://www.apache.org/licenses/LICENSE-2.0") }
                    license { name.set("MIT (nghttp2)"); url.set(
                        "https://github.com/nghttp2/nghttp2/blob/master/COPYING") }
                    license { name.set("MIT (nghttp3)"); url.set(
                        "https://github.com/ngtcp2/nghttp3/blob/main/COPYING") }
                    license { name.set("MIT (ngtcp2)"); url.set("https://github.com/ngtcp2/ngtcp2/blob/main/COPYING") }
                }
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
