package opensource.jmtt2mic

import java.util.concurrent.ArrayBlockingQueue
import java.util.concurrent.ThreadPoolExecutor
import java.util.concurrent.TimeUnit

private fun pythonExecutor(workers: Int, pending: Int, name: String) = ThreadPoolExecutor(
    workers, workers, 0L, TimeUnit.MILLISECONDS, ArrayBlockingQueue<Runnable>(pending),
    { runnable -> Thread(runnable, name).also { it.isDaemon = true } },
    ThreadPoolExecutor.AbortPolicy(),
)

// Shared across Activity/Flutter-engine recreation. In-flight native work
// retains its slot until it finishes.
internal object OfflinePythonExecutor {
    private val executor = pythonExecutor(4, 32, "jasmine-offline")

    fun execute(task: Runnable) = executor.execute(task)
}

internal object ReaderPythonExecutor {
    private val executor = pythonExecutor(2, 8, "jasmine-reader")

    fun execute(task: Runnable) = executor.execute(task)
}
