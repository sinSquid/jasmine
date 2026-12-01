package opensource.jmtt2mic

import java.util.concurrent.ArrayBlockingQueue
import java.util.concurrent.ThreadPoolExecutor
import java.util.concurrent.TimeUnit

// Shared across Activity/Flutter-engine recreation. In-flight native work keeps
// its slot until it actually ends; a new engine cannot double the image budget.
internal object OfflinePythonExecutor {
    private val executor = ThreadPoolExecutor(
        4, 4, 0L, TimeUnit.MILLISECONDS, ArrayBlockingQueue<Runnable>(32),
        { runnable -> Thread(runnable, "jasmine-offline").also { it.isDaemon = true } },
        ThreadPoolExecutor.AbortPolicy(),
    )

    fun execute(task: Runnable) = executor.execute(task)
}
