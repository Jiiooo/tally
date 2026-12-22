import java.util.Properties
import java.util.zip.ZipFile

plugins {
    id("com.android.application")
    // The Flutter Gradle Plugin must be applied after the Android and Kotlin Gradle plugins.
    id("dev.flutter.flutter-gradle-plugin")
}

// Kunci release: android/key.properties (gitignored), lihat key.properties.example.
val keyPropertiesFile = rootProject.file("key.properties")
val keyProperties = Properties().apply {
    if (keyPropertiesFile.exists()) keyPropertiesFile.inputStream().use { load(it) }
}
val missingKeys = listOf("storeFile", "storePassword", "keyAlias", "keyPassword")
    .filter { keyProperties.getProperty(it).isNullOrBlank() }

android {
    namespace = "com.jiiooo.expense_tracker"
    compileSdk = flutter.compileSdkVersion
    ndkVersion = flutter.ndkVersion

    compileOptions {
        sourceCompatibility = JavaVersion.VERSION_17
        targetCompatibility = JavaVersion.VERSION_17
    }

    // UI berbahasa Indonesia; teks bawaan Android dalam bahasa lain tidak perlu dikemas.
    // Android menyimpan bahasa Indonesia dengan kode lama "in" (values-in), bukan "id".
    androidResources { localeFilters += listOf("en", "in") }

    defaultConfig {
        applicationId = "com.jiiooo.expense_tracker"
        // You can update the following values to match your application needs.
        // For more information, see: https://flutter.dev/to/review-gradle-config.
        minSdk = flutter.minSdkVersion
        targetSdk = flutter.targetSdkVersion
        // Uses the version code from pubspec.yaml. When using split APKs, 1000 * ABI_VERSION
        // is added automatically by Flutter. (https://developer.android.com/studio/build/configure-apk-splits#configure-APK-versions)
        // You can force using the value of versionCode by specifying the `-P force-version-code-ignoring-abi=true`
        // flag during build.
        versionCode = flutter.versionCode
        versionName = flutter.versionName
    }

    signingConfigs {
        if (missingKeys.isEmpty()) {
            create("release") {
                storeFile = file(keyProperties.getProperty("storeFile"))
                storePassword = keyProperties.getProperty("storePassword")
                keyAlias = keyProperties.getProperty("keyAlias")
                keyPassword = keyProperties.getProperty("keyPassword")
            }
        }
    }

    buildTypes {
        release {
            // Tidak pernah jatuh ke debug key; lihat preReleaseBuild di bawah.
            signingConfig = signingConfigs.findByName("release")
            proguardFiles(
                getDefaultProguardFile("proguard-android-optimize.txt"),
                "proguard-rules.pro",
            )
        }
    }
}

// Plugin Flutter memaksa ketiga ABI ke abiFilters, jadi tanpa ini APK arm64 ikut
// membawa pustaka ML Kit untuk CPU lain yang tidak punya engine Flutter.
val flutterAbis = mapOf(
    "android-arm" to "armeabi-v7a",
    "android-arm64" to "arm64-v8a",
    "android-x64" to "x86_64",
)
// Tanpa target-platform (gradlew langsung) semua ABI tetap dikemas.
val wantedAbis: List<String> = providers.gradleProperty("target-platform").orNull
    ?.split(",")?.mapNotNull { flutterAbis[it] }?.takeIf { it.isNotEmpty() }
    ?: flutterAbis.values.toList()

androidComponents {
    onVariants(selector().withBuildType("release")) { variant ->
        variant.packaging.jniLibs.excludes.addAll(
            (flutterAbis.values - wantedAbis.toSet()).map { "**/$it/**" })
        // Pustaka native dikompres: APK yang dibagikan sebagai file jauh lebih kecil.
        variant.packaging.jniLibs.useLegacyPackaging.set(true)
    }
}

// Gagalkan build bila APK release memuat ABI yang tidak diminta.
tasks.matching { it.name == "packageRelease" }.configureEach {
    val apkDir = layout.buildDirectory.dir("outputs/apk/release")
    val wanted = wantedAbis
    doLast {
        apkDir.get().asFile.listFiles { f -> f.extension == "apk" }.orEmpty().forEach { apk ->
            val foreign = ZipFile(apk).use { zip ->
                zip.entries().asSequence()
                    .map { it.name }
                    .filter { it.startsWith("lib/") }
                    .map { it.split("/")[1] }
                    .toSet() - wanted.toSet()
            }
            if (foreign.isNotEmpty()) {
                throw GradleException("${apk.name} memuat ABI yang tidak diminta: $foreign")
            }
        }
    }
}

tasks.matching { it.name == "preReleaseBuild" }.configureEach {
    val missing = missingKeys
    doFirst {
        if (missing.isNotEmpty()) {
            throw GradleException(
                "Build release butuh android/key.properties (belum diisi: " +
                    "${missing.joinToString()}). Lihat README.md bagian 'Signing release'.")
        }
    }
}

kotlin {
    compilerOptions {
        jvmTarget = org.jetbrains.kotlin.gradle.dsl.JvmTarget.JVM_17
    }
}

flutter {
    source = "../.."
}
