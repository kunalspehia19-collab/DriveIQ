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

tasks.register<Delete>("clean") {
    delete(rootProject.layout.buildDirectory)
}

// Fixed Namespace Injection for AGP 8+ without afterEvaluate crashes
subprojects {
    val project = this
    if (project.state.executed) {
        configureNamespace(project)
    } else {
        project.beforeEvaluate {
            configureNamespace(project)
        }
    }
}

fun configureNamespace(project: Project) {
    val android = project.extensions.findByName("android") as? com.android.build.gradle.BaseExtension
    if (android != null && android.namespace == null) {
        android.namespace = "com.driveiq.${project.name.replace("-", "_")}"
    }
}