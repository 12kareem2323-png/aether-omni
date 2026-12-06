plugins {
    kotlin("jvm") version "2.2.21"
    id("org.jlleitschuh.gradle.ktlint") version "13.1.0"
}

// Generated bindings use JNA. The native Android application can opt into
// the pinned Compose effect from this catalog when it adds its Android target.
dependencies {
    implementation("net.java.dev.jna:jna:5.17.0")
    implementation("org.jetbrains.kotlinx:kotlinx-coroutines-core:1.10.2")
}
kotlin {
    jvmToolchain(17)
    sourceSets.main { kotlin.srcDir("../../target/bindings/uniffi") }
}
ktlint { filter { exclude { it.file.path.contains("/target/bindings/") } } }
tasks.compileKotlin { doFirst { check(fileTree("../../target/bindings/uniffi").matching { include("**/*.kt") }.files.isNotEmpty()) } }
