// Minimal reflective test runner: finds classes ending in "Test" under a class directory,
// runs every @Test method on a fresh instance with @Before/@After, prints a summary, and
// exits non-zero on any failure.
package castle.localtest

import java.io.File
import java.lang.reflect.InvocationTargetException
import kotlin.system.exitProcess

fun main(args: Array<String>) {
    val root = File(args.firstOrNull() ?: error("usage: LocalRunner <classes-dir>"))
    val classes = root.walkTopDown()
        .filter { it.isFile && it.name.endsWith("Test.class") && !it.name.contains('$') }
        .map { it.relativeTo(root).path.removeSuffix(".class").replace(File.separatorChar, '.') }
        .sorted().toList()
    val loader = Thread.currentThread().contextClassLoader
    val test = loader.loadClass("org.junit.Test") as Class<out Annotation>
    val before = loader.loadClass("org.junit.Before") as Class<out Annotation>
    val after = loader.loadClass("org.junit.After") as Class<out Annotation>
    var passed = 0
    val failures = mutableListOf<String>()
    for (name in classes) {
        val cls = loader.loadClass(name)
        val tests = cls.methods.filter { it.isAnnotationPresent(test) }.sortedBy { it.name }
        if (tests.isEmpty()) continue
        println(cls.simpleName)
        for (m in tests) {
            val start = System.nanoTime()
            val error: Throwable? = try {
                val inst = cls.getDeclaredConstructor().newInstance()
                try {
                    cls.methods.filter { it.isAnnotationPresent(before) }.forEach { it.invoke(inst) }
                    m.invoke(inst)
                    null
                } finally {
                    cls.methods.filter { it.isAnnotationPresent(after) }.forEach { it.invoke(inst) }
                }
            } catch (e: InvocationTargetException) {
                e.targetException
            } catch (e: Throwable) {
                e
            }
            val ms = (System.nanoTime() - start) / 1_000_000
            if (error == null) {
                passed++
                println("  PASS ${m.name} (${ms} ms)")
            } else {
                failures += "${cls.simpleName}.${m.name}: $error"
                println("  FAIL ${m.name}: $error")
                error.stackTrace.take(6).forEach { println("       at $it") }
            }
        }
    }
    println()
    println("Tests: ${passed + failures.size}, passed: $passed, failed: ${failures.size}")
    if (failures.isNotEmpty()) {
        failures.forEach { println("  - $it") }
        exitProcess(1)
    }
}
