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
    project.evaluationDependsOn(":app")
}

// Kotlin by JetBrains 导入时需要这些 Debug JAR，打包任务可能不会生成它们。
if (providers.systemProperty("com.jetbrains.ls.imports.gradle").orNull == "true") {
    subprojects {
        val debugJars = tasks.named {
            it == "createFullJarDebug" || it == "bundleDebugClassesToCompileJar"
        }
        tasks.named { it == "prepareKotlinIdeaImport" }.configureEach {
            dependsOn(debugJars)
        }
    }
}

tasks.register<Delete>("clean") {
    delete(rootProject.layout.buildDirectory)
}
