allprojects {
    repositories {
        google()
        mavenCentral()
        maven { url = uri("https://mvn-repo.admost.com/artifactory/amr-2") }
        // InMobi, Pangle, Liftoff (Vungle) SDK artifacts for AdMost adapters.
        maven { url = uri("https://android-sdk.is.com/") }
        maven { url = uri("https://artifact.bytedance.com/repository/pangle/") }
        maven { url = uri("https://s01.oss.sonatype.org/content/groups/staging/") }
        // Both required by AdMost's Android integration guide.
        maven { url = uri("https://jitpack.io") }
        maven { url = uri("https://verve.jfrog.io/artifactory/verve-gradle-release") }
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
