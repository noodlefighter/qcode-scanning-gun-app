allprojects {
    repositories {
        maven {
            url = uri(rootProject.layout.projectDirectory.dir("../flutter_maven/download.flutter.io"))
        }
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
    if (project.name == "jni" || project.name == "jni_flutter") {
        project.pluginManager.withPlugin("com.android.library") {
            project.dependencies.add("implementation", "androidx.annotation:annotation:1.9.1")
            if (project.name == "jni") {
                project.dependencies.add("implementation", "org.jetbrains.kotlinx:kotlinx-coroutines-core:1.10.2")
            }
        }
    }
}

tasks.register<Delete>("clean") {
    delete(rootProject.layout.buildDirectory)
}
