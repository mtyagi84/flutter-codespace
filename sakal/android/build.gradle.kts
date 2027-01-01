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
// Some plugins (file_picker 8.x) still compile against android-34, but
// flutter_plugin_android_lifecycle requires 36. Raise plugin modules to 36;
// this only changes the compile SDK, not minSdk/targetSdk.
subprojects {
    val raiseCompileSdk = {
        if (plugins.hasPlugin("com.android.library")) {
            (extensions.getByName("android") as groovy.lang.GroovyObject).setProperty("compileSdk", 36)
        }
    }
    if (state.executed) raiseCompileSdk() else afterEvaluate { raiseCompileSdk() }
}
subprojects {
    project.evaluationDependsOn(":app")
}

tasks.register<Delete>("clean") {
    delete(rootProject.layout.buildDirectory)
}
