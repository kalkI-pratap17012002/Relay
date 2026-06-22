plugins {
    alias(libs.plugins.android.application)
    alias(libs.plugins.kotlin.android)
    alias(libs.plugins.kotlin.compose)
    alias(libs.plugins.ksp)
    alias(libs.plugins.hilt)
}

// Release signing material is never committed to the repo. It is sourced from (in order of
// precedence within each lookup): a Gradle property already defined on the `Project` (e.g. passed
// via -P on the CLI or set in the gitignored `local.properties`, which Gradle auto-loads into
// project properties), then an environment variable of the same name. See RELEASE_NOTES.md for
// the exact `keytool` command to generate a keystore and the full list of property names below.
//
// If any of the four values are missing, `releaseSigningConfig` is null and the release build
// type falls back to being unsigned — this must NOT fail Gradle sync or the build; it only means
// `assembleRelease` produces an unsigned APK that cannot be installed without a separate signing
// step (e.g. apksigner) or distributed on Play Store as-is.
fun relayReleaseProperty(name: String): String? {
    val fromProject = providers.gradleProperty(name).orNull
    if (!fromProject.isNullOrBlank()) return fromProject
    val fromEnv = providers.environmentVariable(name).orNull
    if (!fromEnv.isNullOrBlank()) return fromEnv
    return null
}

val relayReleaseStoreFile = relayReleaseProperty("RELAY_RELEASE_STORE_FILE")
val relayReleaseStorePassword = relayReleaseProperty("RELAY_RELEASE_STORE_PASSWORD")
val relayReleaseKeyAlias = relayReleaseProperty("RELAY_RELEASE_KEY_ALIAS")
val relayReleaseKeyPassword = relayReleaseProperty("RELAY_RELEASE_KEY_PASSWORD")

val relayHasReleaseSigningMaterial = listOf(
    relayReleaseStoreFile,
    relayReleaseStorePassword,
    relayReleaseKeyAlias,
    relayReleaseKeyPassword
).all { !it.isNullOrBlank() } && relayReleaseStoreFile?.let { file(it).exists() } == true

android {
    namespace = "com.relay.android"
    compileSdk = 35

    defaultConfig {
        applicationId = "com.relay.android"
        minSdk = 29
        targetSdk = 35
        versionCode = 1
        versionName = "1.0"

        testInstrumentationRunner = "androidx.test.runner.AndroidJUnitRunner"
        vectorDrawables {
            useSupportLibrary = true
        }
    }

    signingConfigs {
        if (relayHasReleaseSigningMaterial) {
            create("release") {
                storeFile = file(relayReleaseStoreFile!!)
                storePassword = relayReleaseStorePassword
                keyAlias = relayReleaseKeyAlias
                keyPassword = relayReleaseKeyPassword
            }
        }
    }

    buildTypes {
        release {
            isMinifyEnabled = true
            isShrinkResources = true
            proguardFiles(
                getDefaultProguardFile("proguard-android-optimize.txt"),
                "proguard-rules.pro"
            )
            signingConfig = if (relayHasReleaseSigningMaterial) {
                signingConfigs.getByName("release")
            } else {
                // No keystore configured in this environment — fall back to an unsigned release
                // build rather than failing Gradle sync/build. See the comment above for the
                // exact property names and RELEASE_NOTES.md for how to provision a keystore.
                null
            }
        }
    }

    compileOptions {
        sourceCompatibility = JavaVersion.VERSION_17
        targetCompatibility = JavaVersion.VERSION_17
    }

    @Suppress("DEPRECATION")
    kotlinOptions {
        jvmTarget = "17"
    }

    buildFeatures {
        compose = true
    }

    packaging {
        resources {
            excludes += "/META-INF/{AL2.0,LGPL2.1}"
        }
    }

    // NullSafeMutableLiveData's detector crashes lintVitalAnalyzeRelease in this AGP/Kotlin
    // toolchain combination ("Found class ...KaCallableMemberCall, but interface was expected") —
    // disabling it is AGP's own documented workaround, surfaced directly in the crash message.
    // This module uses Flow/StateFlow, not LiveData, so nothing is lost by disabling it.
    lint {
        disable += "NullSafeMutableLiveData"
    }
}

dependencies {
    implementation(libs.core.ktx)
    implementation(libs.lifecycle.runtime)
    implementation(libs.activity.compose)

    val composeBom = platform(libs.compose.bom)
    implementation(composeBom)
    implementation(libs.compose.ui)
    implementation(libs.compose.ui.graphics)
    implementation(libs.compose.ui.tooling.preview)
    implementation(libs.compose.material3)
    implementation(libs.compose.material.icons.extended)
    implementation(libs.compose.material3.windowsizeclass)
    implementation(libs.androidx.window)

    implementation(libs.hilt.android)
    ksp(libs.hilt.compiler)
    implementation(libs.hilt.navigation.compose)
    implementation(libs.lifecycle.runtime.compose)

    implementation(project(":core:proto"))
    implementation(project(":core:security"))
    implementation(project(":feature:discovery"))
    implementation(project(":feature:transfer"))
    implementation(project(":feature:capture"))
    implementation(project(":feature:cast"))
    implementation(project(":feature:subtitles"))

    implementation(libs.coroutines.core)
    implementation(libs.coroutines.android)

    testImplementation(libs.junit)
    testImplementation(libs.mockk)

    debugImplementation("androidx.compose.ui:ui-tooling")
    debugImplementation("androidx.compose.ui:ui-test-manifest")
}
