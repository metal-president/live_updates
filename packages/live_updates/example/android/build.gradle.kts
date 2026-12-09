allprojects {
    repositories {
        // Flutter's engine artifacts (io.flutter) come from Flutter's own
        // repository, which the Flutter Gradle plugin adds after these. Not
        // looking for them here first saves requests that CI runners
        // sometimes get refused with "429 Too Many Requests".
        google { content { excludeGroup("io.flutter") } }
        mavenCentral { content { excludeGroup("io.flutter") } }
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
