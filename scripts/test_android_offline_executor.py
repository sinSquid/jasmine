"""Host JVM checks for the actual Android offline dispatch path, without an APK."""
import os
from pathlib import Path
import subprocess
import tempfile
import unittest

from test_android_python_startup import ROOT, kotlin_environment


class OfflineExecutorTest(unittest.TestCase):
    def test_recreated_activities_share_bounded_workers_and_reject_on_ui_thread(self):
        java, stdlib, classpath = kotlin_environment(self)
        source = (ROOT / 'android/app/src/main/kotlin/opensource/jmtt2mic/MainActivity.kt').read_text()
        start = source.index('private fun MethodChannel.Result.withCoroutine(')
        end, depth = source.index('{', start) + 1, 1
        while depth:
            depth += (source[end] == '{') - (source[end] == '}')
            end += 1
        method = source[start:end]
        pool = source[source.index('private val pool ='):source.index('override fun configureFlutterEngine')]
        # The old call form lets this fixture reproduce the original
        # per-Activity executor bug using the original production method.
        dispatch = 'withCoroutine(offline = true, exec = work)' if 'offline: Boolean' in method else 'withCoroutine(exec = work)'
        reader_dispatch = 'withCoroutine(reader = true, exec = work)' if 'reader: Boolean' in method else dispatch
        executor = ROOT / 'android/app/src/main/kotlin/opensource/jmtt2mic/OfflinePythonExecutor.kt'
        executor_source = executor.read_text() if executor.exists() else ''
        with tempfile.TemporaryDirectory(prefix='jasmine-offline-workers-') as temporary:
            directory = Path(temporary)
            (directory / 'Executor.kt').write_text(executor_source)
            (directory / 'Probe.kt').write_text('''
package opensource.jmtt2mic
import java.util.concurrent.*
import java.util.concurrent.atomic.AtomicInteger
object Ui {
    val executor = Executors.newSingleThreadExecutor { Thread(it, "test-ui") }
    val successes = AtomicInteger()
    val rejected = AtomicInteger()
    val wrongThread = AtomicInteger()
    val sanitizedReaderFailure = CountDownLatch(1)
    val done = CountDownLatch(46)
    val rejection = CountDownLatch(1)
}
class Handler {
    fun post(callback: () -> Unit) { Ui.executor.execute(callback) }
}
object Log {
    fun e(tag: String, message: String) { check(!message.contains("fixture-secret")) }
    fun e(tag: String, message: String, error: Exception) { check(error.message?.contains("fixture-secret") != true) }
}
object MethodChannel {
    class Result {
        fun success(value: Any?) {
            if (Thread.currentThread().name != "test-ui") Ui.wrongThread.incrementAndGet()
            Ui.successes.incrementAndGet()
            Ui.done.countDown()
        }
        fun error(code: String, message: String?, details: Any?) {
            if (Thread.currentThread().name != "test-ui") Ui.wrongThread.incrementAndGet()
            if (code == "reader_failed") {
                check(message?.contains("fixture-secret") != true && details == null)
                Ui.sanitizedReaderFailure.countDown()
                return
            }
            check(code == "offline_busy" || code == "reader_busy")
            Ui.rejected.incrementAndGet()
            Ui.rejection.countDown()
        }
        fun notImplemented() { error("unexpected", null, null) }
    }
}
class ActivityHarness {
    private val uiThreadHandler = Handler()
    private val notImplementedToken = Any()
''' + pool + '\n' + method + '''
    fun submit(work: () -> Any?) { MethodChannel.Result().''' + dispatch + ''' }
    fun submitReader(work: () -> Any?) { MethodChannel.Result().''' + reader_dispatch + ''' }
    fun close() { pool.shutdown(); check(pool.awaitTermination(3, TimeUnit.SECONDS)) }
}
fun main() {
    val first = ActivityHarness()
    val recreated = ActivityHarness()
    val release = CountDownLatch(1)
    val fourStarted = CountDownLatch(4)
    val eightStarted = CountDownLatch(8)
    val readerStarted = CountDownLatch(2)
    val readerActive = AtomicInteger()
    val readerPeak = AtomicInteger()
    val active = AtomicInteger()
    val peak = AtomicInteger()
    val work: () -> Any? = {
        val count = active.incrementAndGet()
        peak.updateAndGet { old -> maxOf(old, count) }
        fourStarted.countDown()
        eightStarted.countDown()
        try { check(release.await(5, TimeUnit.SECONDS)); "ok" }
        finally { active.decrementAndGet() }
    }
    val readerWork: () -> Any? = {
        val count = readerActive.incrementAndGet()
        readerPeak.updateAndGet { old -> maxOf(old, count) }
        readerStarted.countDown()
        try { check(release.await(5, TimeUnit.SECONDS)); "page" }
        finally { readerActive.decrementAndGet() }
    }
    try {
        repeat(4) { first.submit(work) }
        check(fourStarted.await(2, TimeUnit.SECONDS))
        first.submitReader(readerWork)
        recreated.submitReader(readerWork)
        check(readerStarted.await(2, TimeUnit.SECONDS)) { "downloads blocked reader workers" }
        repeat(4) { recreated.submit(work) }
        eightStarted.await(300, TimeUnit.MILLISECONDS)
        check(peak.get() <= 4) { "Activity recreation started " + peak.get() + " offline workers" }
        // Four active plus 32 queued requests are accepted across both owners.
        repeat(28) { recreated.submit(work) }
        recreated.submit(work)
        check(Ui.rejection.await(2, TimeUnit.SECONDS))
        check(Ui.rejected.get() == 1)
        repeat(8) { recreated.submitReader(readerWork) }
        recreated.submitReader(readerWork)
        release.countDown()
        check(Ui.done.await(3, TimeUnit.SECONDS))
        check(Ui.successes.get() == 46)
        check(Ui.rejected.get() == 2)
        check(Ui.wrongThread.get() == 0)
        check(peak.get() == 4)
        check(readerPeak.get() == 2)
        first.submitReader { throw IllegalStateException("proxy input fixture-secret") }
        check(Ui.sanitizedReaderFailure.await(2, TimeUnit.SECONDS))
    } finally {
        release.countDown()
        first.close()
        recreated.close()
        Ui.executor.shutdown()
        check(Ui.executor.awaitTermination(3, TimeUnit.SECONDS))
    }
}
''')
            output = directory / 'classes'
            compiled = subprocess.run(
                [java, '-cp', classpath, 'org.jetbrains.kotlin.cli.jvm.K2JVMCompiler',
                 '-no-stdlib', '-no-reflect', '-classpath', classpath, '-d', str(output),
                 *map(str, directory.glob('*.kt'))],
                capture_output=True, text=True, timeout=45)
            self.assertEqual(compiled.returncode, 0, compiled.stdout + compiled.stderr)
            result = subprocess.run(
                [java, '-cp', str(output) + os.pathsep + str(stdlib),
                 'opensource.jmtt2mic.ProbeKt'],
                capture_output=True, text=True, timeout=15)
            self.assertEqual(result.returncode, 0, result.stdout + result.stderr)


if __name__ == '__main__':
    unittest.main()
