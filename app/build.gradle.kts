import org.jetbrains.kotlin.gradle.dsl.JvmTarget
import java.util.Properties

plugins {
    id("com.android.application")
    id("org.jetbrains.kotlin.android")
    id("org.jetbrains.kotlin.plugin.compose")
}

// Version: bump versionName for each public release. The build number comes from GitHub Actions
// (GITHUB_RUN_NUMBER) so every cloud build installs as an update over the previous one.
val appVersionName = "2.6.0"

// "Add from phone" page, served by GitHub Pages from /docs of the repository that builds the app.
val pairingPageUrl = System.getenv("GITHUB_REPOSITORY")?.let { repo ->
    val (owner, name) = repo.split('/', limit = 2)
    "https://${owner.lowercase()}.github.io/$name/add/"
} ?: "https://bobbyrigzz-hue.github.io/RiggyIptv/add/"
val buildNumber = (System.getenv("GITHUB_RUN_NUMBER")?.toIntOrNull() ?: 0) + 100

// Release signing comes from environment variables (GitHub secrets) or a local keystore.properties file.
// Nothing secret is stored in this repository.
val keystoreProps = Properties().apply {
    val f = rootProject.file("keystore.properties")
    if (f.exists()) f.inputStream().use { load(it) }
}
fun signingValue(env: String, prop: String): String? =
    System.getenv(env)?.takeIf { it.isNotBlank() } ?: keystoreProps.getProperty(prop)?.takeIf { it.isNotBlank() }

val releaseStoreFile = signingValue("RIGGY_KEYSTORE_PATH", "storeFile")
val releaseStorePassword = signingValue("RIGGY_KEYSTORE_PASSWORD", "storePassword")
val releaseKeyAlias = signingValue("RIGGY_KEY_ALIAS", "keyAlias") ?: "riggyiptv"
val releaseKeyPassword = signingValue("RIGGY_KEY_PASSWORD", "keyPassword") ?: releaseStorePassword
val hasReleaseSigning = releaseStoreFile != null && releaseStorePassword != null && file(releaseStoreFile).exists()

android {
    namespace = "com.riggyiptv.app"
    compileSdk = 35

    defaultConfig {
        applicationId = "com.riggyiptv.app"
        minSdk = 23
        targetSdk = 35
        versionCode = buildNumber
        versionName = appVersionName
        manifestPlaceholders["appLabel"] = "RiggyIPTV"
        buildConfigField("String", "PAIRING_PAGE_URL", "\"$pairingPageUrl\"")
        buildConfigField("boolean", "OWN_UPDATES", "true")
    }

    signingConfigs {
        if (hasReleaseSigning) {
            create("release") {
                storeFile = file(releaseStoreFile!!)
                storePassword = releaseStorePassword
                keyAlias = releaseKeyAlias
                keyPassword = releaseKeyPassword
            }
        }
    }

    buildTypes {
        debug {
            applicationIdSuffix = ".debug"
            versionNameSuffix = "-debug"
            manifestPlaceholders["appLabel"] = "RiggyIPTV Debug"
        }
        release {
            isMinifyEnabled = true
            isShrinkResources = true
            proguardFiles(getDefaultProguardFile("proguard-android-optimize.txt"), "proguard-rules.pro")
            if (hasReleaseSigning) signingConfig = signingConfigs.getByName("release")
        }
        // For app stores (./gradlew assembleStore): they bring new versions themselves, and don't want an app to do that.
        create("store") {
            initWith(getByName("release"))
            matchingFallbacks += "release"
            buildConfigField("boolean", "OWN_UPDATES", "false")
        }
    }

    compileOptions {
        sourceCompatibility = JavaVersion.VERSION_17
        targetCompatibility = JavaVersion.VERSION_17
    }

    buildFeatures {
        compose = true
        buildConfig = true
    }

    lint {
        abortOnError = false
        checkReleaseBuilds = false
    }

    packaging {
        resources.excludes += listOf("/META-INF/{AL2.0,LGPL2.1}", "/META-INF/*.kotlin_module")
    }

    testOptions {
        unitTests.isReturnDefaultValues = true
    }
}

kotlin {
    compilerOptions {
        jvmTarget.set(JvmTarget.JVM_17)
    }
}

dependencies {
    val composeBom = platform("androidx.compose:compose-bom:2024.12.01")
    implementation(composeBom)
    implementation("androidx.activity:activity-compose:1.9.3")
    implementation("androidx.compose.ui:ui")
    implementation("androidx.compose.foundation:foundation")
    implementation("androidx.compose.material3:material3")
    implementation("androidx.compose.material:material-icons-extended")
    implementation("androidx.lifecycle:lifecycle-runtime-ktx:2.8.7")
    implementation("androidx.lifecycle:lifecycle-viewmodel-compose:2.8.7")

    val media3 = "1.5.1"
    implementation("androidx.media3:media3-exoplayer:$media3")
    implementation("androidx.media3:media3-exoplayer-hls:$media3")
    implementation("androidx.media3:media3-datasource-okhttp:$media3")
    implementation("androidx.media3:media3-ui:$media3")
    implementation("androidx.media3:media3-common:$media3")
    implementation("androidx.media3:media3-datasource:$media3")
    implementation("androidx.media3:media3-extractor:$media3")

    implementation("io.coil-kt:coil-compose:2.7.0")
    implementation("com.google.zxing:core:3.5.3")
    implementation("org.jetbrains.kotlinx:kotlinx-coroutines-android:1.9.0")

    testImplementation("junit:junit:4.13.2")
}
