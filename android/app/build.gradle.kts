plugins { id("com.android.application"); id("org.jetbrains.kotlin.android") }
android {
    testOptions { unitTests.isReturnDefaultValues = true }
    sourceSets { getByName("debug") { assets.srcDir("../../assets/creaturelab") } }
    namespace = "jp.signlink.blowmagic"
    compileSdk = 35
    defaultConfig { applicationId = "jp.signlink.blowmagic.prototype"; minSdk = 26; targetSdk = 35; versionCode = 4; versionName = "0.5.0" }
    compileOptions { sourceCompatibility = JavaVersion.VERSION_17; targetCompatibility = JavaVersion.VERSION_17 }
    kotlinOptions { jvmTarget = "17" }
}
dependencies {
    debugImplementation("com.google.android.filament:filament-utils-android:1.74.0")
    testImplementation("junit:junit:4.13.2")
    implementation("androidx.activity:activity-ktx:1.10.1")
    implementation("androidx.camera:camera-camera2:1.4.2")
    implementation("androidx.camera:camera-lifecycle:1.4.2")
    implementation("androidx.camera:camera-view:1.4.2")
    implementation("androidx.camera:camera-mlkit-vision:1.4.2")
    implementation("com.google.mlkit:face-detection:16.1.7")
    implementation("com.google.ar:core:1.48.0")
}
