plugins {
    alias(libs.plugins.android.library)
    alias(libs.plugins.kotlin.android)
    alias(libs.plugins.ksp)
    alias(libs.plugins.hilt)
}

android {
    namespace = "com.relay.android.feature.cast"
    compileSdk = 35

    defaultConfig {
        minSdk = 29
        testInstrumentationRunner = "androidx.test.runner.AndroidJUnitRunner"
        consumerProguardFiles("consumer-rules.pro")
    }

    buildTypes {
        release {
            isMinifyEnabled = false
            proguardFiles(
                getDefaultProguardFile("proguard-android-optimize.txt"),
                "proguard-rules.pro"
            )
        }
    }

    compileOptions {
        sourceCompatibility = JavaVersion.VERSION_17
        targetCompatibility = JavaVersion.VERSION_17
    }

    kotlinOptions {
        jvmTarget = "17"
    }

    testOptions {
        unitTests.isReturnDefaultValues = true
    }

    // See app/build.gradle.kts for why this is disabled (lintVitalAnalyzeRelease crash in this
    // AGP/Kotlin toolchain combination, not a real LiveData usage issue in this module).
    lint {
        disable += "NullSafeMutableLiveData"
    }
}

dependencies {
    implementation(libs.core.ktx)
    implementation(project(":core:proto"))
    implementation(project(":feature:capture"))
    implementation(project(":feature:discovery"))
    // api (not implementation): CastViewModel.startPretimedCues/SubtitleCueModel cross this
    // module's public surface (:app passes SubtitleCueModel lists parsed by SubtitleFileLoader
    // straight into CastViewModel), so feature:subtitles' types must be visible transitively,
    // same rationale as the webrtc `api` dependency below.
    api(project(":feature:subtitles"))
    implementation(libs.coroutines.core)
    implementation(libs.coroutines.android)

    implementation(libs.hilt.android)
    ksp(libs.hilt.compiler)
    implementation(libs.lifecycle.viewmodel.ktx)

    implementation(libs.okhttp)
    // api (not implementation): :app's CastReceiverScreen needs org.webrtc.SurfaceViewRenderer/
    // VideoTrack/EglBase.Context directly to host a renderer for CastViewModel.remoteVideoTrack,
    // so the WebRTC types this module's public API exposes (CastViewModel.remoteVideoTrack,
    // CastViewModel.eglBaseContext()) must be visible transitively to consumers.
    api(libs.webrtc)

    testImplementation(libs.junit)
    testImplementation(libs.mockk)
    testImplementation(libs.coroutines.test)
}
