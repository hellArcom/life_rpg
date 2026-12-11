import com.android.build.gradle.internal.api.ApkVariantOutputImpl
import java.io.File
import java.util.Properties

plugins {
    id("com.android.application")
    id("kotlin-android")
    id("dev.flutter.flutter-gradle-plugin")
}

// F-Droid : Flutter ajoute Play Core (bibliothèque non libre).
// On le retire de la résolution pour qu'aucune classe ne finisse dans l'APK.
configurations.all {
    exclude(group = "com.google.android.play")
}

// Signature : les secrets vivent dans android/key.properties (non versionné).
// F-Droid ne fournit pas ce fichier : il compile et signe l'APK lui-même.
val keyPropertiesFile = rootProject.file("key.properties")
val signingProps = Properties()
val hasKeyProperties = keyPropertiesFile.exists()
if (hasKeyProperties) {
    keyPropertiesFile.inputStream().use { signingProps.load(it) }
}

val requiredSigningKeys = listOf("storeFile", "storePassword", "keyAlias", "keyPassword")
if (hasKeyProperties) {
    val missing = requiredSigningKeys.filter { signingProps.getProperty(it).isNullOrBlank() }
    if (missing.isNotEmpty()) {
        throw GradleException(
            "android/key.properties est incomplet. Champs manquants : ${missing.joinToString(", ")}."
        )
    }
}

// storeFile accepte un chemin absolu ou un chemin relatif à android/.
val keystoreFile: File? = if (hasKeyProperties) {
    val raw = signingProps.getProperty("storeFile").trim()
    val candidate = file(raw)
    if (candidate.exists()) candidate else rootProject.file(raw)
} else {
    null
}

if (keystoreFile != null && !keystoreFile.exists()) {
    throw GradleException(
        "Keystore introuvable : ${signingProps.getProperty("storeFile")}. " +
            "Corrige storeFile dans android/key.properties."
    )
}

kotlin {
    compilerOptions {
        jvmTarget.set(org.jetbrains.kotlin.gradle.dsl.JvmTarget.JVM_17)
    }
}

android {
    namespace = "com.arcom.life_rpg"
    compileSdk = 36
    ndkVersion = flutter.ndkVersion

    compileOptions {
        isCoreLibraryDesugaringEnabled = true
        sourceCompatibility = JavaVersion.VERSION_17
        targetCompatibility = JavaVersion.VERSION_17
    }

    defaultConfig {
        applicationId = "com.arcom.life_rpg"
        minSdk = flutter.minSdkVersion
        targetSdk = 35
        versionCode = flutter.versionCode
        versionName = flutter.versionName
    }

    signingConfigs {
        if (keystoreFile != null) {
            create("release") {
                storeFile = keystoreFile
                storePassword = signingProps.getProperty("storePassword")
                keyAlias = signingProps.getProperty("keyAlias")
                keyPassword = signingProps.getProperty("keyPassword")
            }
        }
    }

    buildTypes {
        debug {
            applicationIdSuffix = ".test"
        }
        release {
            isMinifyEnabled = true
            isShrinkResources = true
            proguardFiles(
                getDefaultProguardFile("proguard-android-optimize.txt"),
                "proguard-rules.pro"
            )
            // Sans key.properties, l'APK reste non signé : c'est le cas attendu
            // pour F-Droid, qui appose sa propre signature.
            signingConfig = if (keystoreFile != null) signingConfigs.getByName("release") else null
        }
    }

    applicationVariants.configureEach {
        val variant = this
        variant.outputs.forEach { output ->
            val abiCodes = mapOf("armeabi-v7a" to 1, "arm64-v8a" to 2, "x86_64" to 3)
            val abiCode = abiCodes[output.filters.firstOrNull { it.filterType == "ABI" }?.identifier]
            if (abiCode != null) {
                (output as ApkVariantOutputImpl).versionCodeOverride = variant.versionCode * 10 + abiCode
            }
        }
    }
}

dependencies {
    coreLibraryDesugaring("com.android.tools:desugar_jdk_libs:2.1.4")
}

flutter {
    source = "../.."
}
