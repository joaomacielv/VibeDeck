plugins {
    id("com.android.application")
    id("org.jetbrains.kotlin.plugin.compose")
}

android {
    namespace = "app.vibedeck"
    compileSdk = 36
    defaultConfig {
        applicationId = "app.vibedeck"
        minSdk = 26
        targetSdk = 36
        versionCode = 8
        versionName = "1.7"
    }
    // Same key in every version: Android refuses an update signed by someone else.
    val keystore = rootProject.file("signing/vibedeck.keystore")
    if (keystore.exists()) signingConfigs.getByName("debug") { storeFile = keystore }
    buildTypes {
        release {
            isMinifyEnabled = true
            isShrinkResources = true
            proguardFiles(getDefaultProguardFile("proguard-android-optimize.txt"))
            // Installed straight from the Mac, outside any store: the local key is enough.
            signingConfig = signingConfigs.getByName("debug")
        }
    }
    buildFeatures { compose = true }
    // Translations shared with the Mac app.
    sourceSets.getByName("main").assets.directories.add(rootProject.file("../i18n").path)
}

dependencies {
    implementation(platform("androidx.compose:compose-bom:2025.11.00"))
    implementation("androidx.compose.ui:ui")
    implementation("androidx.compose.foundation:foundation")
    implementation("androidx.compose.material3:material3")
    implementation("androidx.activity:activity-compose:1.11.0")
    implementation("com.squareup.okhttp3:okhttp:4.12.0")
    testImplementation("junit:junit:4.13.2")
    testImplementation("org.json:json:20240303")
}

// The tests read the translations: changing a text must run them again.
tasks.withType<Test>().configureEach { inputs.dir(rootProject.file("../i18n")).withPropertyName("i18n") }
