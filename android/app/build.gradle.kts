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
        versionCode = 7
        versionName = "1.6"
    }
    // Mesma chave em toda versão: o Android recusa uma atualização assinada por outra pessoa.
    val keystore = rootProject.file("signing/vibedeck.keystore")
    if (keystore.exists()) signingConfigs.getByName("debug") { storeFile = keystore }
    buildTypes {
        release {
            isMinifyEnabled = true
            isShrinkResources = true
            proguardFiles(getDefaultProguardFile("proguard-android-optimize.txt"))
            // App instalado direto pelo Mac, fora da loja: a chave local basta.
            signingConfig = signingConfigs.getByName("debug")
        }
    }
    buildFeatures { compose = true }
}

dependencies {
    implementation(platform("androidx.compose:compose-bom:2025.11.00"))
    implementation("androidx.compose.ui:ui")
    implementation("androidx.compose.foundation:foundation")
    implementation("androidx.compose.material3:material3")
    implementation("androidx.activity:activity-compose:1.11.0")
    implementation("com.squareup.okhttp3:okhttp:4.12.0")
    testImplementation("junit:junit:4.13.2")
}
