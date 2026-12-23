group = "com.chenyilong.cyl_cronet"
version = "0.3.0"

// io.github.chenyilong:cyl-curl-networking-cronet and its Cronet dependencies live in a static Maven repository inside
// https://github.com/ChenYilong/CYLCURLNetworking (Binaries/android/maven). Use the checkout when this plugin is
// inside it, otherwise the same files over raw.githubusercontent.com. Override with -PcylCronetMavenUrl=... .
val cylCronetMavenUrl: Any =
    (findProperty("cylCronetMavenUrl") as String?)
        ?: file("../../../../Binaries/android/maven").takeIf { it.isDirectory }
        ?: "https://raw.githubusercontent.com/ChenYilong/CYLCURLNetworking/master/Binaries/android/maven"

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

// With the engines enabled, also look in mavenLocal: they are not released yet.
val cylUseMavenLocal = findProperty("cylEnginesVersion") != null

// The app resolves this plugin's dependencies with its own repositories, so add the repository to every project.
rootProject.allprojects {
    repositories {
        google()
        mavenCentral()
        maven { url = uri(cylCronetMavenUrl) }
        if (cylUseMavenLocal) mavenLocal()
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

    defaultConfig {
        minSdk = 24
        consumerProguardFiles("consumer-rules.pro")
    }

}

kotlin {
    compilerOptions {
        jvmTarget = org.jetbrains.kotlin.gradle.dsl.JvmTarget.JVM_17
    }
}

dependencies {
    val cylCronetVersion = "0.3.0"
    implementation("io.github.chenyilong:cyl-curl-networking-cronet:$cylCronetVersion")
}

// Optional, UNVERIFIED: the OkHttp-style client with switchable engines (the `cyl_http_client` channel). Set
// `-PcylEnginesVersion=<version>` once `cyl-curl-networking` and its engines are released (or published to mavenLocal
// from android/ in the CYLCURLNetworking repository). Without it nothing below is compiled.
val cylEnginesVersion = findProperty("cylEnginesVersion") as String?
if (cylEnginesVersion != null) {
    // By the public interface type: with android.newDsl=false (the Flutter template) the script accessor fails to cast.
    extensions.getByType(com.android.build.api.dsl.LibraryExtension::class.java)
        .sourceSets.getByName("main").java.srcDir("src/engines/kotlin")
    dependencies {
        implementation("io.github.chenyilong:cyl-curl-networking:$cylEnginesVersion")
        implementation("io.github.chenyilong:cyl-curl-networking-engine-curl:$cylEnginesVersion")
        implementation("io.github.chenyilong:cyl-curl-networking-engine-cronet:$cylEnginesVersion")
    }
}
