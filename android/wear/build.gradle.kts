plugins {
    id("com.android.application")
}

android {
    namespace = "com.ghostthread.ghost_thread.wear"
    compileSdk = 37
    defaultConfig {
        applicationId = "com.ghostthread.ghost_thread"
        minSdk = 30
        targetSdk = 36
        versionCode = 2
        versionName = "2.0.0"
    }
}

dependencies {
    implementation("com.google.android.gms:play-services-wearable:19.0.0")
    implementation("androidx.wear.tiles:tiles:1.5.0")
    implementation("androidx.wear.protolayout:protolayout:1.3.0")
}
