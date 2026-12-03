import com.android.build.api.dsl.LibraryExtension
import org.gradle.api.tasks.compile.JavaCompile
import org.jetbrains.kotlin.gradle.dsl.JvmTarget
import org.jetbrains.kotlin.gradle.tasks.KotlinCompile

allprojects {
    repositories {
        google()
        mavenCentral()
    }
}

val newBuildDir: Directory =
    rootProject.layout.buildDirectory
        .dir("../../build")
        .get()
rootProject.layout.buildDirectory.value(newBuildDir)

subprojects {
    val newSubprojectBuildDir: Directory = newBuildDir.dir(project.name)
    project.layout.buildDirectory.value(newSubprojectBuildDir)
}

subprojects {
    if (name != "app") {
        // Register before plugins apply com.android.library so this runs after the plugin's
        // build.gradle sets compileSdk but before AGP finalizes variants / AAR metadata checks.
        afterEvaluate {
            if (plugins.hasPlugin("com.android.library")) {
                extensions.configure<LibraryExtension> {
                    if ((compileSdk ?: 0) < 36) {
                        compileSdk = 36
                    }
                }
            }
        }
    }
    tasks.withType<JavaCompile>().configureEach {
        if (!options.compilerArgs.contains("-Xlint:-options")) {
            options.compilerArgs.add("-Xlint:-options")
        }
    }
    if (name == "file_picker") {
        // file_picker 11.0.3 skips org.jetbrains.kotlin.android on AGP 9+ assuming
        // android.builtInKotlin=true, which breaks when android.builtInKotlin=false.
        plugins.withId("com.android.library") {
            if (!plugins.hasPlugin("org.jetbrains.kotlin.android") &&
                !plugins.hasPlugin("com.android.built-in-kotlin")
            ) {
                pluginManager.apply("org.jetbrains.kotlin.android")
            }
        }
        tasks.withType<KotlinCompile>().configureEach {
            compilerOptions {
                jvmTarget.set(JvmTarget.JVM_17)
            }
        }
    }
}

subprojects {
    project.evaluationDependsOn(":app")
}

tasks.register<Delete>("clean") {
    delete(rootProject.layout.buildDirectory)
}
