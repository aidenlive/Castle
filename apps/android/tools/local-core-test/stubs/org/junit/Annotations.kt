// Local stand-ins for JUnit 4 annotations, used only by tools/local-core-test/run.sh
// (this sandbox has no JUnit jar). Gradle CI compiles the same tests against real JUnit 4.
package org.junit

@Retention(AnnotationRetention.RUNTIME)
@Target(AnnotationTarget.FUNCTION)
annotation class Test

@Retention(AnnotationRetention.RUNTIME)
@Target(AnnotationTarget.FUNCTION)
annotation class Before

@Retention(AnnotationRetention.RUNTIME)
@Target(AnnotationTarget.FUNCTION)
annotation class After
