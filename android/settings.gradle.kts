pluginManagement {
    repositories {
        google()
        mavenCentral()
        gradlePluginPortal()
    }
    plugins {
        id("com.android.library") version "8.13.2"
        id("org.jetbrains.kotlin.android") version "2.1.21"
    }
}

dependencyResolutionManagement {
    repositoriesMode.set(RepositoriesMode.FAIL_ON_PROJECT_REPOS)
    repositories {
        // Cronet (org.chromium.net) from this repository's own Maven mirror, so the build checks the mirror.
        maven { url = uri("../Binaries/android/maven") }
        google()
        mavenCentral()
    }
}

rootProject.name = "CYLCURLNetworking-android"
include(":cylcronet")
include(":cyllocalproxy")
// An OkHttp-style client (OkHttp engine by default) and its optional libcurl and Cronet engines.
include(":cylnetworking")
include(":cylnetworking-curl")
include(":cylnetworking-cronet")
