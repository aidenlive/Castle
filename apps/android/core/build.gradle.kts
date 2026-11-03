// :core is pure Kotlin/JVM with no third-party runtime dependencies: CRP models and client,
// signing, SSDP, Roku ECP, DLNA, receiver registry, app queue, compatibility, media server.
import org.jetbrains.kotlin.gradle.dsl.JvmTarget

plugins {
    alias(libs.plugins.kotlin.jvm)
}

// Bytecode level 17 on whatever JDK runs Gradle (CI uses 21); no toolchain download needed.
java {
    sourceCompatibility = JavaVersion.VERSION_17
    targetCompatibility = JavaVersion.VERSION_17
}

kotlin {
    compilerOptions { jvmTarget.set(JvmTarget.JVM_17) }
}

dependencies {
    testImplementation(libs.junit)
    testImplementation(libs.kotlin.test.junit)
}

tasks.test {
    // Fixtures are found by walking up from the working directory to packages/contracts.
    workingDir = rootDir
    // CASTLE_SIM_PORT, when set, enables the end-to-end test against packages/sim.
    System.getenv("CASTLE_SIM_PORT")?.let { environment("CASTLE_SIM_PORT", it) }
}
