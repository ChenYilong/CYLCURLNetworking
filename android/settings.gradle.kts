pluginManagement {
    repositories {
        google()
        mavenCentral()
        gradlePluginPortal()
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
