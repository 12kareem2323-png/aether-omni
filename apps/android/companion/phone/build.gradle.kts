plugins {
    id("com.android.application")
    id("org.jetbrains.kotlin.plugin.compose")
}

// Default builds remain small and work on every supported CPU. The optional
// build carries the ARM64 model and runtime without adding network permissions.
val topics = providers.gradleProperty("topics").orNull == "true"

android {
    namespace = "io.github.kareem2323.aetheromni"
    compileSdk { version = release(37) { minorApiLevel = 2 } }
    defaultConfig {
        applicationId = "io.github.kareem2323.aetheromni"
        minSdk = 26
        targetSdk = 37
        versionCode = 4200
        versionName = "0.12.0"
        testInstrumentationRunner = "androidx.test.runner.AndroidJUnitRunner"
    }
    sourceSets.getByName("main").apply {
        res.directories.add("../brand")
        kotlin.directories.add(if (topics) "src/topics/kotlin" else "src/lite/kotlin")
    }
    if (topics) {
        check(file("../.models/assets/topics/model.onnx").isFile) { "Run python3 stage_topics.py first." }
        defaultConfig.ndk.abiFilters.add("arm64-v8a")
        androidResources.noCompress.add("onnx")
        sourceSets.getByName("main").assets.directories.add("../.models/assets")
        sourceSets.getByName("androidTest").apply {
            kotlin.directories.add("src/topicTests/kotlin")
            assets.directories.add("../.models/test-assets")
        }
    }
    compileOptions {
        sourceCompatibility = JavaVersion.VERSION_17
        targetCompatibility = JavaVersion.VERSION_17
    }
    buildFeatures { compose = true }
    buildTypes {
        debug { applicationIdSuffix = ".debug" }
        release {
            if (topics) proguardFiles("topics.pro")
            isMinifyEnabled = true
            isShrinkResources = true
            proguardFiles(getDefaultProguardFile("proguard-android-optimize.txt"), "proguard-rules.pro")
        }
    }
}

dependencies {
    implementation(project(":notebook"))
    if (topics) implementation("com.microsoft.onnxruntime:onnxruntime-android:1.28.0")
    implementation(platform("androidx.compose:compose-bom:2026.12.00"))
    implementation("androidx.activity:activity-compose:1.13.1")
    implementation("androidx.lifecycle:lifecycle-viewmodel-compose:2.11.1")
    implementation("androidx.lifecycle:lifecycle-runtime-compose:2.11.1")
    implementation("androidx.compose.foundation:foundation")
    implementation("androidx.compose.material:material-icons-extended:1.7.8")
    implementation("androidx.compose.ui:ui")
    implementation("com.google.zxing:core:3.6.0")
    implementation("androidx.compose.material3:material3")
    implementation("androidx.window:window:1.5.1")
    implementation("androidx.camera:camera-camera2:1.7.0")
    implementation("androidx.camera:camera-lifecycle:1.7.0")
    implementation("androidx.camera:camera-view:1.7.0")
    androidTestImplementation(platform("androidx.compose:compose-bom:2026.12.00"))
    androidTestImplementation("androidx.compose.ui:ui-test-junit4")
    androidTestImplementation("androidx.test.ext:junit:1.3.0")
    androidTestImplementation("androidx.test:runner:1.7.0")
    debugImplementation("androidx.compose.ui:ui-test-manifest")
}
