plugins {
    alias(libs.plugins.kotlin.jvm)
    alias(libs.plugins.kotlin.serialization)
}

// Built by whatever JDK runs Gradle (17 or later), for the 17 the app is compiled to.
java {
    sourceCompatibility = JavaVersion.VERSION_17
    targetCompatibility = JavaVersion.VERSION_17
}

kotlin {
    compilerOptions { jvmTarget.set(org.jetbrains.kotlin.gradle.dsl.JvmTarget.JVM_17) }
}

dependencies {
    implementation(libs.kotlinx.serialization.json)
    testImplementation(kotlin("test"))
    testImplementation(platform(libs.junit.bom))
    testImplementation(libs.junit.jupiter)
    testRuntimeOnly(libs.junit.launcher)
}

tasks.test {
    useJUnitPlatform()
    testLogging { events("failed"); showStandardStreams = true }
    // The sample books and the table of rare characters are the iPhone app's own files.
    val resources = layout.projectDirectory.dir("../../ViewerDUO/Resources")
    inputs.dir(resources).withPropertyName("resources")
    systemProperty("viewerduo.resources", resources.asFile.canonicalPath)
    systemProperty("java.awt.headless", "true")
}
