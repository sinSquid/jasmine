"""Host JVM regression for the Android Python initialization lock.

Compiles the actual method body against tiny JVM stubs, using only an existing
Gradle compiler cache. No Android build, dependency download or device is used.
"""
import os
from pathlib import Path
import re
import shutil
import subprocess
import tempfile
import unittest

ROOT = Path(__file__).resolve().parent.parent


def kotlin_environment(test):
    java_home = os.environ.get('JAVA_HOME')
    java = str(Path(java_home) / 'bin/java') if java_home else shutil.which('java')
    if not java:
        test.skipTest('A host JDK is required')
    cache = Path.home() / '.gradle/caches/modules-2/files-2.1'
    settings = (ROOT / 'android/settings.gradle.kts').read_text()
    version = re.search(
        r'id\("org.jetbrains.kotlin.android"\) version "([^"]+)"', settings)[1]

    def jar(group, artifact, fixed_version=None):
        directory = cache / group / artifact
        if fixed_version:
            directory /= fixed_version
        matches = list(directory.rglob(f'{artifact}-*.jar'))
        if not matches:
            test.skipTest(f'Existing {artifact} compiler dependency is unavailable')
        return sorted(matches)[-1]

    stdlib = jar('org.jetbrains.kotlin', 'kotlin-stdlib', version)
    dependencies = [
        jar('org.jetbrains.kotlin', 'kotlin-compiler-embeddable', version),
        stdlib,
        jar('org.jetbrains.kotlin', 'kotlin-script-runtime', version),
        jar('org.jetbrains.kotlin', 'kotlin-reflect'),
        jar('org.jetbrains.kotlinx', 'kotlinx-coroutines-core-jvm'),
        jar('org.jetbrains', 'annotations'),
        jar('org.jetbrains.intellij.deps', 'trove4j'),
    ]
    return java, stdlib, os.pathsep.join(map(str, dependencies))


class PythonStartupTest(unittest.TestCase):
    def test_recreated_activities_share_one_python_initialization(self):
        java, stdlib, classpath = kotlin_environment(self)
        source = (ROOT / 'android/app/src/main/kotlin/opensource/jmtt2mic/MainActivity.kt').read_text()
        start = source.index('private fun offlineModule()')
        end, depth = source.index('{', start) + 1, 1
        while depth:
            depth += (source[end] == '{') - (source[end] == '}')
            end += 1
        method = source[start:end]
        if source[:start].rstrip().endswith('@Synchronized'):
            method = '@Synchronized\n' + method
        with tempfile.TemporaryDirectory(prefix='jasmine-python-lock-') as temporary:
            directory = Path(temporary)
            (directory / 'Python.kt').write_text('''
package com.chaquo.python
import java.util.concurrent.CountDownLatch
import java.util.concurrent.TimeUnit
import java.util.concurrent.atomic.AtomicBoolean
import java.util.concurrent.atomic.AtomicInteger
class PyObject
class Python {
    fun getModule(name: String): PyObject = module
    companion object {
        val entered = CountDownLatch(1)
        val secondCheck = CountDownLatch(1)
        val allowStart = CountDownLatch(1)
        val starts = AtomicInteger(0)
        private val started = AtomicBoolean(false)
        private val module = PyObject()
        private val instance = Python()
        fun isStarted(): Boolean {
            if (starts.get() > 0) secondCheck.countDown()
            return started.get()
        }
        fun start(platform: Any) {
            starts.incrementAndGet()
            entered.countDown()
            check(allowStart.await(3, TimeUnit.SECONDS))
            check(!started.getAndSet(true)) { "Python.start called twice" }
        }
        fun getInstance(): Python { check(started.get()); return instance }
    }
}
''')
            (directory / 'Platform.kt').write_text('''
package com.chaquo.python.android
class AndroidPlatform(context: Any)
''')
            (directory / 'Probe.kt').write_text('''
import com.chaquo.python.Python
import com.chaquo.python.android.AndroidPlatform
import java.util.concurrent.Executors
import java.util.concurrent.TimeUnit
class ActivityHarness {
    val applicationContext = Any()
    fun call() = offlineModule()
''' + method + '''
}
fun main() {
    val workers = Executors.newFixedThreadPool(2)
    try {
        val first = workers.submit<com.chaquo.python.PyObject> { ActivityHarness().call() }
        check(Python.entered.await(2, TimeUnit.SECONDS))
        val second = workers.submit<com.chaquo.python.PyObject> { ActivityHarness().call() }
        // A broken per-Activity lock reaches the second isStarted while the
        // first start is held. A process-wide lock prevents reaching it.
        Python.secondCheck.await(300, TimeUnit.MILLISECONDS)
        Python.allowStart.countDown()
        check(first.get(2, TimeUnit.SECONDS) === second.get(2, TimeUnit.SECONDS))
        check(Python.starts.get() == 1)
        ActivityHarness().call()
        check(Python.starts.get() == 1)
    } finally {
        Python.allowStart.countDown()
        workers.shutdownNow()
    }
}
''')
            output = directory / 'classes'
            compiled = subprocess.run(
                [java, '-cp', classpath, 'org.jetbrains.kotlin.cli.jvm.K2JVMCompiler',
                 '-no-stdlib', '-no-reflect', '-classpath', classpath,
                 '-d', str(output), *map(str, directory.glob('*.kt'))],
                capture_output=True, text=True, timeout=45)
            self.assertEqual(compiled.returncode, 0, compiled.stdout + compiled.stderr)
            result = subprocess.run(
                [java, '-cp', str(output) + os.pathsep + str(stdlib), 'ProbeKt'],
                capture_output=True, text=True, timeout=10)
            self.assertEqual(result.returncode, 0, result.stdout + result.stderr)


if __name__ == '__main__':
    unittest.main()
