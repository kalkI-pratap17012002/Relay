pluginManagement {
    repositories {
        google()
        mavenCentral()
        gradlePluginPortal()
    }
}

dependencyResolutionManagement {
    repositoriesMode.set(RepositoriesMode.FAIL_ON_PROJECT_REPOS)
    repositories {
        google()
        mavenCentral()
    }
}

rootProject.name = "Relay"

include(":app")
include(":core:proto")
include(":core:security")
include(":feature:discovery")
include(":feature:transfer")
include(":feature:capture")
include(":feature:cast")
include(":feature:subtitles")
