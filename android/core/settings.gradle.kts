// Lets this folder be built and tested by itself, with nothing of Android on the machine:
//
//     cd android/core && ../gradlew test
//
// The app's own build (../settings.gradle.kts) takes the folder as its module ":core" and does not read this file.
pluginManagement {
    repositories {
        mavenCentral()
        gradlePluginPortal()
    }
}

dependencyResolutionManagement {
    repositories {
        mavenCentral()
    }
    versionCatalogs {
        create("libs") { from(files("../gradle/libs.versions.toml")) }
    }
}

rootProject.name = "core"
