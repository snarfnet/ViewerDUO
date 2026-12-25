import org.jetbrains.kotlin.gradle.dsl.JvmTarget

plugins {
    alias(libs.plugins.android.application)
    alias(libs.plugins.kotlin.android)
    alias(libs.plugins.kotlin.compose)
}

android {
    namespace = "com.tokyonasu.viewerduo"
    compileSdk = 36

    defaultConfig {
        applicationId = "com.tokyonasu.viewerduo"
        // 29: the fonts of the system can be asked for by name of their file, and files are reached through the picker.
        minSdk = 29
        targetSdk = 36
        versionCode = 1
        // CI names the commit it built, and the word about the app says it: a reader who fetched a newer build can
        // tell that it went on.
        versionName = "0.1 (" + (System.getenv("GITHUB_SHA")?.take(7) ?: "dev") + ")"
    }

    // The app that is tried out is signed with one key from build to build, so that a newer one goes on over the one
    // on a reader's telephone and the shelf stays. That key is no secret: it lies in this repository, and its password
    // stands here. It says nothing about where an app comes from and is for trying out only. A key for a store never
    // comes into the repository. CI asks every app it builds whether it is signed with this one (scripts/signer.py).
    signingConfigs {
        getByName("debug") {
            storeFile = rootProject.file("preview.keystore")
            storePassword = "viewerduo-preview"
            keyAlias = "preview"
            keyPassword = "viewerduo-preview"
        }
    }

    buildTypes {
        release { isMinifyEnabled = false }
    }

    compileOptions {
        sourceCompatibility = JavaVersion.VERSION_17
        targetCompatibility = JavaVersion.VERSION_17
    }

    buildFeatures { compose = true }

    // The sample books and the pictures of the hand are the iPhone app's own files: one copy serves both apps.
    sourceSets["main"].assets.srcDir(layout.buildDirectory.dir("sharedAssets"))

    lint { abortOnError = false }
}

kotlin {
    compilerOptions { jvmTarget.set(JvmTarget.JVM_17) }
}

val sharedAssets by tasks.registering(Sync::class) {
    from("../../ViewerDUO/Resources") { include("restaurant_ja.txt", "giant_en.txt", "gaiji.txt") }
    from("../../ViewerDUO/Resources/Hand") {
        include("*.webp")
        into("hand")
    }
    into(layout.buildDirectory.dir("sharedAssets"))
}

tasks.named("preBuild") { dependsOn(sharedAssets) }

dependencies {
    implementation(project(":core"))
    implementation(libs.androidx.core.ktx)
    implementation(libs.androidx.activity.compose)
    implementation(libs.androidx.lifecycle.runtime.compose)
    implementation(libs.androidx.window)
    implementation(platform(libs.compose.bom))
    implementation(libs.compose.ui)
    implementation(libs.compose.ui.graphics)
    implementation(libs.compose.foundation)
    implementation(libs.compose.material3)
    implementation(libs.kotlinx.coroutines.android)
    implementation(libs.kotlinx.serialization.json)
}
