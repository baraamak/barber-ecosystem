plugins { id("com.android.application") }
android {
    namespace = "com.baraamak.barberecosystem"
    compileSdk = 36
    defaultConfig {
        applicationId = "com.baraamak.barberecosystem"
        minSdk = 26
        targetSdk = 36
        versionCode = 20
        versionName = "0.20-beta"
    }
    buildTypes { release { isMinifyEnabled = false } }
    compileOptions { sourceCompatibility = JavaVersion.VERSION_17; targetCompatibility = JavaVersion.VERSION_17 }
}
