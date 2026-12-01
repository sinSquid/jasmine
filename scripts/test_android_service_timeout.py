"""Verify the dataSync timeout callback without running an Android service."""
import os
import subprocess
import tempfile
from pathlib import Path
import unittest

from test_android_python_startup import ROOT, kotlin_environment


class ForegroundServiceTimeoutTest(unittest.TestCase):
    def test_timeout_stops_service_instead_of_leaving_framework_noop(self):
        java, stdlib, classpath = kotlin_environment(self)
        source = (ROOT / 'android/app/src/main/kotlin/opensource/jmtt2mic/DownloadForegroundService.kt').read_text()
        signature = 'override fun onTimeout('
        method = ''
        if signature in source:
            start = source.index(signature)
            end, depth = source.index('{', start) + 1, 1
            while depth:
                depth += (source[end] == '{') - (source[end] == '}')
                end += 1
            method = source[start:end]
        with tempfile.TemporaryDirectory(prefix='jasmine-service-timeout-') as temporary:
            directory = Path(temporary)
            source_path = directory / 'Probe.kt'
            source_path.write_text('''
open class Service {
    var stops = 0
    open fun onTimeout(startId: Int, fgsType: Int) {}
    fun stopSelf() { stops++ }
}
class DownloadForegroundService : Service() {
''' + method + '''
}
fun main() {
    val service = DownloadForegroundService()
    service.onTimeout(1, 1)
    check(service.stops == 1) { "Timed-out foreground service was left running" }
    service.onTimeout(2, 1)
    check(service.stops == 2)
}
''')
            output = directory / 'classes'
            compiled = subprocess.run(
                [java, '-cp', classpath, 'org.jetbrains.kotlin.cli.jvm.K2JVMCompiler',
                 '-no-stdlib', '-no-reflect', '-classpath', classpath,
                 '-d', str(output), str(source_path)],
                capture_output=True, text=True, timeout=45)
            self.assertEqual(compiled.returncode, 0, compiled.stdout + compiled.stderr)
            result = subprocess.run(
                [java, '-cp', str(output) + os.pathsep + str(stdlib), 'ProbeKt'],
                capture_output=True, text=True, timeout=10)
            self.assertEqual(result.returncode, 0, result.stdout + result.stderr)


if __name__ == '__main__':
    unittest.main()
