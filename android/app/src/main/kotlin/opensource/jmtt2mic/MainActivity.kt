package opensource.jmtt2mic

import android.content.ContentValues
import com.chaquo.python.Python
import com.chaquo.python.android.AndroidPlatform
import android.content.Intent
import android.graphics.BitmapFactory
import android.os.Build
import android.os.Environment
import android.os.Handler
import android.os.Looper
import android.provider.MediaStore
import android.util.Log
import android.view.Display
import android.view.KeyEvent
import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.EventChannel
import io.flutter.plugin.common.MethodCall
import io.flutter.plugin.common.MethodChannel
import java.util.concurrent.Executors
import java.util.concurrent.RejectedExecutionException
import java.io.File
import opensource.jenny.Jni
import java.util.concurrent.LinkedBlockingQueue
import android.hardware.biometrics.BiometricPrompt
import java.util.concurrent.TimeUnit
import android.os.CancellationSignal

class MainActivity : FlutterActivity() {

    private val uiThreadHandler = Handler(Looper.getMainLooper())
    private val pool =
        Executors.newCachedThreadPool { runnable -> Thread(runnable).also { it.isDaemon = true } }

    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        // 初始化
        Jni.init(context.filesDir.absolutePath)
        // channel
        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, "methods").setMethodCallHandler(
            this::methods
        )
        //
        EventChannel(flutterEngine.dartExecutor.binaryMessenger, "volume_button")
            .setStreamHandler(volumeStreamHandler)
        // super
        super.configureFlutterEngine(flutterEngine)
    }

    private fun methods(call: MethodCall, result: MethodChannel.Result) {
        val offline = call.method == "offlineChapterPages" || call.method == "offlineSavePage"
        val reader = when (call.method) {
            "readerChapterPages", "readerPageFile", "deleteReaderPage", "clearReaderPages" -> true
            else -> false
        }
        result.withCoroutine(offline = offline, reader = reader) {
            when (call.method) {
                "invoke" -> Jni.invoke(call.arguments<String>())
                "saveImageFileToGallery" -> saveImageFileToGallery(call.arguments<String>()!!)
                "androidGetModes" -> {
                    modes()
                }
                "androidSetMode" -> {
                    setMode(call.argument("mode")!!)
                }
                "androidGetVersion" -> Build.VERSION.SDK_INT
                "androidStorageRoot" -> storageRoot()
                "androidDefaultExportsDir" -> androidDefaultExportsDir().absolutePath
                "androidMkdirs" -> androidMkdirs(
                    call.arguments<String>() ?: throw Exception("need arg"),
                )
                "picturesDir" -> picturesDir().absolutePath
                "offlineDownloadDirectory" -> offlineDirectory().absolutePath
                "offlineChapterPages" -> offlineModule().callAttr(
                    "pages", call.offlineNumber("album", 1), call.offlineNumber("chapter", 1)
                ).toString()
                "readerChapterPages" -> offlineModule().callAttr(
                    "reader_pages", call.offlineNumber("album", 1), call.offlineNumber("chapter", 1),
                    call.readerProxy()
                ).toString()
                "readerPageFile", "deleteReaderPage" -> {
                    val name = call.stringArg("name")
                    require(!name.isNullOrEmpty()) { "Invalid reader image name" }
                    val root = readerDirectory().absolutePath
                    val album = call.offlineNumber("album", 1)
                    val chapter = call.offlineNumber("chapter", 1)
                    val index = call.offlineNumber("index", 0)
                    val page = if (call.method == "readerPageFile") {
                        offlineModule().callAttr("reader_file", root, album, chapter, index, name, call.readerProxy())
                    } else {
                        offlineModule().callAttr("delete_reader_file", root, album, chapter, index, name)
                    }
                    page.toString()
                }
                "clearReaderPages" -> {
                    offlineModule().callAttr("clear_reader_files", readerDirectory().absolutePath)
                    true
                }
                "offlineSavePage" -> {
                    val album = call.offlineNumber("album", 1)
                    val chapter = call.offlineNumber("chapter", 1)
                    val index = call.offlineNumber("index", 0)
                    val name = call.stringArg("name")
                    require(!name.isNullOrEmpty()) { "Invalid offline image name" }
                    val target = File(offlineDirectory(), "$album/$chapter/$index.img.part")
                    offlineModule().callAttr("save", album, chapter, index, name, target.absolutePath)
                    true
                }
                "verifyAuthentication" -> auth()
                "showDownloadNotification" -> showDownloadNotification(
                    call.stringArg("title") ?: "正在下载",
                    call.stringArg("text") ?: "",
                    call.intArg("progress"),
                    call.intArg("max"),
                )
                "cancelDownloadNotification" -> cancelDownloadNotification()
                else -> notImplementedToken
            }
        }
    }

    private fun offlineDirectory() = File(filesDir, "offline-jm-v1")
    private fun readerDirectory() = File(cacheDir, "jm-reader-v1")

    private fun MethodCall.readerProxy() = requireNotNull(stringArg("proxy")) { "Invalid reader proxy" }

    private fun offlineModule(): com.chaquo.python.PyObject {
        // The Python runtime is process-wide, including across Activity instances.
        synchronized(Python::class.java) {
            if (!Python.isStarted()) Python.start(AndroidPlatform(applicationContext))
        }
        return Python.getInstance().getModule("offline_jm")
    }

    private val notImplementedToken = Any()
    private fun MethodChannel.Result.withCoroutine(
        offline: Boolean = false, reader: Boolean = false, exec: () -> Any?
    ) {
        val task = Runnable {
            try {
                val data = exec()
                uiThreadHandler.post {
                    when (data) {
                        notImplementedToken -> {
                            notImplemented()
                        }
                        is Unit, null -> {
                            success(null)
                        }
                        else -> {
                            success(data)
                        }
                    }
                }
            } catch (e: Exception) {
                if (reader) {
                    Log.e("Method", "Reader request failed")
                    val orderChanged = e.message?.endsWith("章节页序发生变化") == true
                    uiThreadHandler.post {
                        if (orderChanged) error("reader_order_changed", "章节页序发生变化，请刷新章节", null)
                        else error("reader_failed", "读取失败，请重试或检查代理设置", null)
                    }
                } else {
                    Log.e("Method", "Exception", e)
                    uiThreadHandler.post { error("", e.message, "") }
                }
            }
        }
        try {
            when {
                reader -> ReaderPythonExecutor.execute(task)
                offline -> OfflinePythonExecutor.execute(task)
                else -> pool.submit(task)
            }
        } catch (_: RejectedExecutionException) {
            uiThreadHandler.post {
                if (reader) {
                    error("reader_busy", "图片加载繁忙，请稍后重试", null)
                } else {
                    error("offline_busy", "离线下载繁忙，请稍后重试", null)
                }
            }
        }
    }

    private fun saveImageFileToGallery(path: String) {
        val options = BitmapFactory.Options().apply { inJustDecodeBounds = true }
        BitmapFactory.decodeFile(path, options)
        val mime = options.outMimeType
        require(options.outWidth > 0 && options.outHeight > 0 && mime?.startsWith("image/") == true) {
            "Unable to inspect image"
        }
        val extension = android.webkit.MimeTypeMap.getSingleton().getExtensionFromMimeType(mime)
            ?: throw IllegalArgumentException("Unsupported image format")
        var uri: android.net.Uri? = null
        try {
            val values = ContentValues().apply {
                put(MediaStore.MediaColumns.DISPLAY_NAME, "${System.currentTimeMillis()}.$extension")
                put(MediaStore.MediaColumns.MIME_TYPE, mime)
                if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.Q) {
                    put(MediaStore.MediaColumns.RELATIVE_PATH, Environment.DIRECTORY_PICTURES)
                    put(MediaStore.MediaColumns.IS_PENDING, 1)
                }
            }
            val inserted = contentResolver.insert(MediaStore.Images.Media.EXTERNAL_CONTENT_URI, values)
                ?: throw java.io.IOException("Unable to create gallery entry")
            uri = inserted
            val output = contentResolver.openOutputStream(inserted)
                ?: throw java.io.IOException("Unable to open gallery entry")
            output.use {
                java.io.File(path).inputStream().use { source -> source.copyTo(it) }
            }
            if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.Q) {
                val ready = ContentValues().apply { put(MediaStore.MediaColumns.IS_PENDING, 0) }
                if (contentResolver.update(inserted, ready, null, null) < 1) {
                    throw java.io.IOException("Unable to publish gallery entry")
                }
            }
        } catch (e: Exception) {
            uri?.let { try { contentResolver.delete(it, null, null) } catch (_: Exception) {} }
            throw e
        }
    }

    // fps mods
    private fun mixDisplay(): Display? {
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.R) {
            display?.let {
                return it
            }
        }
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.M) {
            windowManager.defaultDisplay?.let {
                return it
            }
        }
        return null
    }

    private fun modes(): List<String> {
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.M) {
            mixDisplay()?.let { display ->
                return display.supportedModes.map { mode ->
                    mode.toString()
                }
            }
        }
        return ArrayList()
    }

    private fun setMode(string: String) {
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.M) {
            mixDisplay()?.let { display ->
                if (string == "") {
                    uiThreadHandler.post {
                        window.attributes = window.attributes.also { attr ->
                            attr.preferredDisplayModeId = 0
                        }
                    }
                    return
                }
                return display.supportedModes.forEach { mode ->
                    if (mode.toString() == string) {
                        uiThreadHandler.post {
                            window.attributes = window.attributes.also { attr ->
                                attr.preferredDisplayModeId = mode.modeId
                            }
                        }
                        return
                    }
                }
            }
        }
    }

// volume_buttons

    private var volumeEvents: EventChannel.EventSink? = null

    private val volumeStreamHandler = object : EventChannel.StreamHandler {

        override fun onListen(arguments: Any?, events: EventChannel.EventSink?) {
            volumeEvents = events
        }

        override fun onCancel(arguments: Any?) {
            volumeEvents = null
        }
    }

    override fun onKeyDown(keyCode: Int, event: KeyEvent?): Boolean {
        volumeEvents?.let {
            if (keyCode == KeyEvent.KEYCODE_VOLUME_DOWN) {
                uiThreadHandler.post {
                    it.success("DOWN")
                }
                return true
            }
            if (keyCode == KeyEvent.KEYCODE_VOLUME_UP) {
                uiThreadHandler.post {
                    it.success("UP")
                }
                return true
            }
        }
        return super.onKeyDown(keyCode, event)
    }

    private fun MethodCall.stringArg(key: String): String? {
        val value = argument<Any>(key)
        return value as? String
    }

    private fun MethodCall.intArg(key: String): Int {
        return when (val value = argument<Any>(key)) {
            is Int -> value
            is Long -> value.toInt()
            is Number -> value.toInt()
            else -> 0
        }
    }

    private fun MethodCall.offlineNumber(key: String, minimum: Long): Long {
        val value = when (val argument = argument<Any>(key)) {
            is Int -> argument.toLong()
            is Long -> argument
            else -> throw IllegalArgumentException("Invalid offline $key")
        }
        require(value >= minimum) { "Invalid offline $key" }
        return value
    }

    private fun showDownloadNotification(
        title: String,
        text: String,
        progress: Int,
        max: Int,
    ): Boolean {
        val intent = Intent(this, DownloadForegroundService::class.java).apply {
            putExtra(DownloadForegroundService.EXTRA_TITLE, title)
            putExtra(DownloadForegroundService.EXTRA_TEXT, text)
            putExtra(DownloadForegroundService.EXTRA_PROGRESS, progress)
            putExtra(DownloadForegroundService.EXTRA_MAX, max)
        }
        return try {
            if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) {
                startForegroundService(intent)
            } else {
                startService(intent)
            }
            true
        } catch (e: Exception) {
            Log.e("DownloadNotification", "start failed", e)
            false
        }
    }

    private fun cancelDownloadNotification() {
        try {
            stopService(Intent(this, DownloadForegroundService::class.java))
        } catch (e: Exception) {
            Log.e("DownloadNotification", "stop failed", e)
        }
    }

    fun storageRoot(): String {
        return Environment.getExternalStorageDirectory().absolutePath
    }

    private fun picturesDir(): File {
        return Environment.getExternalStoragePublicDirectory(Environment.DIRECTORY_PICTURES)
            ?: throw java.lang.IllegalStateException()
    }

    private fun downloadsDir(): File {
        return Environment.getExternalStoragePublicDirectory(Environment.DIRECTORY_DOWNLOADS)
            ?: throw java.lang.IllegalStateException()
    }

    private fun defaultJennyDir(): File {
        return File(downloadsDir(), "jmtt2mic")
    }

    private fun androidDefaultExportsDir(): File {
        return File(defaultJennyDir(), "exports")
    }

    private fun androidMkdirs(path: String) {
        val dir = File(path)
        if (!dir.isDirectory && !dir.mkdirs()) {
            throw java.io.IOException("Unable to create directory")
        }
    }
    private fun auth(): Boolean {
        val queue = LinkedBlockingQueue<Boolean>(1)
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.P) {
            var mBiometricPrompt = BiometricPrompt.Builder(this)
                .setTitle("验证身份")
                .setDescription("需要验证您的身份")
                .setNegativeButton(
                    "取消", mainExecutor
                ) { _, _ -> queue.offer(false) }
                .build()


            var mCancellationSignal = CancellationSignal()
            mCancellationSignal.setOnCancelListener {
                queue.offer(false)
            }

            var mAuthenticationCallback = object : BiometricPrompt.AuthenticationCallback() {
                override fun onAuthenticationError(errorCode: Int, errString: CharSequence?) {
                    super.onAuthenticationError(errorCode, errString)
                    queue.offer(false)
                }


                override fun onAuthenticationSucceeded(result1: BiometricPrompt.AuthenticationResult?) {
                    super.onAuthenticationSucceeded(result1)
                    queue.offer(true)
                }
            }

            mBiometricPrompt.authenticate(
                mCancellationSignal,
                mainExecutor,
                mAuthenticationCallback
            )

            return try {
                queue.poll(55, TimeUnit.SECONDS) ?: false
            } finally {
                mCancellationSignal.cancel()
            }
        }
        return false
    }

}
