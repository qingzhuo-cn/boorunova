package com.boorunova.app

import android.app.LocaleManager
import android.app.PictureInPictureParams
import android.app.WallpaperManager
import android.appwidget.AppWidgetManager
import android.content.ComponentName
import android.content.Context
import android.content.Intent
import android.content.pm.PackageManager
import android.content.pm.ShortcutInfo
import android.content.pm.ShortcutManager
import android.content.res.Configuration
import android.graphics.Bitmap
import android.graphics.BitmapFactory
import android.graphics.drawable.Icon
import android.media.MediaMetadataRetriever
import android.net.Uri
import android.os.Build
import android.os.LocaleList
import android.util.Rational
import android.view.WindowManager
import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.EventChannel
import io.flutter.plugin.common.MethodChannel
import org.json.JSONArray
import org.json.JSONObject
import java.io.File
import java.io.FileInputStream
import java.io.FileOutputStream
import java.util.concurrent.Executors

class MainActivity : FlutterActivity() {
    private val bgExecutor = Executors.newSingleThreadExecutor()
    private var pipEventSink: EventChannel.EventSink? = null
    private var intentEventSink: EventChannel.EventSink? = null
    private var initialIntentConsumed = false

    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        val messenger = flutterEngine.dartExecutor.binaryMessenger

        MethodChannel(messenger, "boorunova/privacy_screen")
            .setMethodCallHandler { call, result ->
                if (call.method == "setSecure") {
                    val enabled = call.argument<Boolean>("enabled") ?: false
                    if (enabled) {
                        window.addFlags(WindowManager.LayoutParams.FLAG_SECURE)
                    } else {
                        window.clearFlags(WindowManager.LayoutParams.FLAG_SECURE)
                    }
                    result.success(null)
                } else {
                    result.notImplemented()
                }
            }

        MethodChannel(messenger, "boorunova/player_brightness")
            .setMethodCallHandler { call, result ->
                if (call.method == "setBrightness") {
                    val value = call.argument<Double>("value")
                    val attrs = window.attributes
                    attrs.screenBrightness = if (value == null) {
                        WindowManager.LayoutParams.BRIGHTNESS_OVERRIDE_NONE
                    } else {
                        value.toFloat().coerceIn(0.02f, 1.0f)
                    }
                    window.attributes = attrs
                    result.success(null)
                } else {
                    result.notImplemented()
                }
            }

        MethodChannel(messenger, "boorunova/foreground_downloads")
            .setMethodCallHandler { call, result ->
                val intent = Intent(this, DownloadForegroundService::class.java)
                when (call.method) {
                    "start", "update" -> {
                        intent.action = DownloadForegroundService.ACTION_START
                        intent.putExtra(
                            DownloadForegroundService.EXTRA_TITLE,
                            call.argument<String>("title") ?: "Downloads",
                        )
                        intent.putExtra(
                            DownloadForegroundService.EXTRA_TEXT,
                            call.argument<String>("text") ?: "",
                        )
                        try {
                            if (call.method == "start") {
                                startForegroundService(intent)
                            } else {
                                startService(intent)
                            }
                            result.success(null)
                        } catch (e: Exception) {
                            result.error("FOREGROUND_SERVICE_ERROR", e.message, null)
                        }
                    }
                    "stop" -> {
                        try {
                            stopService(intent)
                            result.success(null)
                        } catch (e: Exception) {
                            result.error("FOREGROUND_SERVICE_ERROR", e.message, null)
                        }
                    }
                    else -> result.notImplemented()
                }
            }

        // 壁纸设置通道：后台线程流式写入 WallpaperManager，避免主线程卡顿/OOM
        MethodChannel(messenger, "boorunova/wallpaper")
            .setMethodCallHandler { call, result ->
                if (call.method != "setWallpaper") {
                    result.notImplemented()
                    return@setMethodCallHandler
                }
                val filePath = call.argument<String>("filePath")
                val target = call.argument<String>("target") ?: "both"
                if (filePath.isNullOrBlank()) {
                    result.error("INVALID_ARGS", "Missing filePath", null)
                    return@setMethodCallHandler
                }
                bgExecutor.execute {
                    try {
                        val file = File(filePath)
                        if (!file.exists() || !file.isFile) {
                            runOnUiThread {
                                result.error("FILE_NOT_FOUND", "Wallpaper file missing", null)
                            }
                            return@execute
                        }
                        val flags = when (target) {
                            "home" -> WallpaperManager.FLAG_SYSTEM
                            "lock" -> WallpaperManager.FLAG_LOCK
                            else -> WallpaperManager.FLAG_SYSTEM or WallpaperManager.FLAG_LOCK
                        }
                        val manager = WallpaperManager.getInstance(applicationContext)
                        FileInputStream(file).use { fis ->
                            manager.setStream(fis, null, true, flags)
                        }
                        runOnUiThread { result.success(true) }
                    } catch (e: Exception) {
                        runOnUiThread {
                            result.error("WALLPAPER_ERROR", e.message, null)
                        }
                    }
                }
            }

        // 视频画中画（PiP）通道：API 26+ 进入 PiP，API 31+ 支持自动进入
        MethodChannel(messenger, "boorunova/pip")
            .setMethodCallHandler { call, result ->
                when (call.method) {
                    "isSupported" -> {
                        result.success(isPipSupported())
                    }
                    "enterPip" -> {
                        if (!isPipSupported()) {
                            result.success(false)
                            return@setMethodCallHandler
                        }
                        val w = call.argument<Int>("width") ?: 16
                        val h = call.argument<Int>("height") ?: 9
                        try {
                            val params = buildPipParams(w, h, autoEnter = null)
                            val ok = enterPictureInPictureMode(params)
                            result.success(ok)
                        } catch (e: Exception) {
                            result.error("PIP_ERROR", e.message, null)
                        }
                    }
                    "setAutoPip" -> {
                        if (!isPipSupported() || Build.VERSION.SDK_INT < Build.VERSION_CODES.S) {
                            result.success(null)
                            return@setMethodCallHandler
                        }
                        val enabled = call.argument<Boolean>("enabled") ?: false
                        val w = call.argument<Int>("width") ?: 16
                        val h = call.argument<Int>("height") ?: 9
                        try {
                            setPictureInPictureParams(buildPipParams(w, h, autoEnter = enabled))
                            result.success(null)
                        } catch (e: Exception) {
                            result.error("PIP_ERROR", e.message, null)
                        }
                    }
                    else -> result.notImplemented()
                }
            }

        EventChannel(messenger, "boorunova/pip_events")
            .setStreamHandler(object : EventChannel.StreamHandler {
                override fun onListen(arguments: Any?, events: EventChannel.EventSink?) {
                    pipEventSink = events
                }

                override fun onCancel(arguments: Any?) {
                    pipEventSink = null
                }
            })

        // 外部 Intent 接收通道（分享图片/链接、自定义 Scheme）
        MethodChannel(messenger, "boorunova/intents")
            .setMethodCallHandler { call, result ->
                when (call.method) {
                    "getInitialIntent" -> {
                        if (initialIntentConsumed) {
                            result.success(null)
                            return@setMethodCallHandler
                        }
                        initialIntentConsumed = true
                        extractIntentPayload(intent) { payload ->
                            runOnUiThread { result.success(payload) }
                        }
                    }
                    "clearIncomingCache" -> {
                        bgExecutor.execute {
                            try {
                                val dir = File(cacheDir, "shared_incoming")
                                if (dir.exists()) {
                                    dir.listFiles()?.forEach { it.delete() }
                                }
                            } catch (_: Exception) {
                            }
                            runOnUiThread { result.success(null) }
                        }
                    }
                    else -> result.notImplemented()
                }
            }

        EventChannel(messenger, "boorunova/intent_events")
            .setStreamHandler(object : EventChannel.StreamHandler {
                override fun onListen(arguments: Any?, events: EventChannel.EventSink?) {
                    intentEventSink = events
                }

                override fun onCancel(arguments: Any?) {
                    intentEventSink = null
                }
            })

        // 视频指定时间帧 PNG 导出通道（MediaMetadataRetriever 绕开 Flutter Texture 截屏黑屏）
        MethodChannel(messenger, "boorunova/video_frame")
            .setMethodCallHandler { call, result ->
                if (call.method != "extractFramePng") {
                    result.notImplemented()
                    return@setMethodCallHandler
                }
                val url = call.argument<String>("url")
                val positionMs = call.argument<Number>("positionMs")?.toLong() ?: 0L
                val rawHeaders = call.argument<Map<*, *>>("headers")
                if (url.isNullOrBlank()) {
                    result.error("INVALID_ARGS", "Missing video url", null)
                    return@setMethodCallHandler
                }
                bgExecutor.execute {
                    val retriever = MediaMetadataRetriever()
                    try {
                        val headers = HashMap<String, String>()
                        rawHeaders?.forEach { (k, v) ->
                            if (k != null && v != null) {
                                headers[k.toString()] = v.toString()
                            }
                        }
                        if (url.startsWith("http://") || url.startsWith("https://")) {
                            retriever.setDataSource(url, headers)
                        } else {
                            retriever.setDataSource(url)
                        }
                        val frame = retriever.getFrameAtTime(
                            positionMs.coerceAtLeast(0L) * 1000L,
                            MediaMetadataRetriever.OPTION_CLOSEST,
                        )
                        if (frame == null) {
                            runOnUiThread { result.success(null) }
                            return@execute
                        }
                        val dir = File(cacheDir, "video_frames")
                        if (!dir.exists()) dir.mkdirs()
                        val outFile = File(dir, "frame_${System.currentTimeMillis()}.png")
                        FileOutputStream(outFile).use { fos ->
                            frame.compress(Bitmap.CompressFormat.PNG, 100, fos)
                        }
                        frame.recycle()
                        runOnUiThread { result.success(outFile.absolutePath) }
                    } catch (e: Exception) {
                        runOnUiThread {
                            result.error("VIDEO_FRAME_ERROR", e.message, null)
                        }
                    } finally {
                        try {
                            retriever.release()
                        } catch (_: Exception) {
                        }
                    }
                }
            }

        // 桌面画框小组件通道：把本地已缓存图片缩放到 <= 720px 后写入私有目录并刷新 RemoteViews
        MethodChannel(messenger, "boorunova/home_widget")
            .setMethodCallHandler { call, result ->
                when (call.method) {
                    "syncFeed" -> {
                        val locked = call.argument<Boolean>("locked") ?: false
                        val rawEntries = call.argument<List<*>>("entries") ?: emptyList<Any>()
                        bgExecutor.execute {
                            try {
                                val widgetDir = File(filesDir, "widget_gallery")
                                if (!widgetDir.exists()) widgetDir.mkdirs()
                                val outArray = JSONArray()
                                val keepNames = HashSet<String>()
                                if (!locked) {
                                    rawEntries.take(12).forEachIndexed { idx, raw ->
                                        val map = raw as? Map<*, *> ?: return@forEachIndexed
                                        val srcPath = map["imagePath"]?.toString() ?: return@forEachIndexed
                                        val srcFile = File(srcPath)
                                        if (!srcFile.exists() || !srcFile.isFile) return@forEachIndexed
                                        val dstName = "slot_$idx.jpg"
                                        val dstFile = File(widgetDir, dstName)
                                        if (scaleCopyToJpeg(srcFile, dstFile, maxDim = 720)) {
                                            keepNames.add(dstName)
                                            outArray.put(
                                                JSONObject().apply {
                                                    put("postId", map["postId"]?.toString() ?: "")
                                                    put("serverId", map["serverId"]?.toString() ?: "")
                                                    put("caption", map["caption"]?.toString() ?: "")
                                                    put("rating", map["rating"]?.toString() ?: "s")
                                                    put("imagePath", dstFile.absolutePath)
                                                },
                                            )
                                        }
                                    }
                                }
                                widgetDir.listFiles()?.forEach { f ->
                                    if (!keepNames.contains(f.name)) f.delete()
                                }
                                val prefs = getSharedPreferences(
                                    BooruGalleryWidgetProvider.PREFS_NAME,
                                    Context.MODE_PRIVATE,
                                )
                                prefs.edit()
                                    .putBoolean(BooruGalleryWidgetProvider.KEY_LOCKED, locked)
                                    .putString(BooruGalleryWidgetProvider.KEY_ENTRIES, outArray.toString())
                                    .putInt(BooruGalleryWidgetProvider.KEY_INDEX, 0)
                                    .apply()
                                runOnUiThread {
                                    BooruGalleryWidgetProvider.updateAllWidgets(applicationContext)
                                    result.success(true)
                                }
                            } catch (e: Exception) {
                                runOnUiThread {
                                    result.error("WIDGET_ERROR", e.message, null)
                                }
                            }
                        }
                    }
                    "isPinSupported" -> {
                        val mgr = AppWidgetManager.getInstance(applicationContext)
                        result.success(mgr.isRequestPinAppWidgetSupported)
                    }
                    "requestPinWidget" -> {
                        val mgr = AppWidgetManager.getInstance(applicationContext)
                        if (!mgr.isRequestPinAppWidgetSupported) {
                            result.success(false)
                        } else {
                            val comp = ComponentName(applicationContext, BooruGalleryWidgetProvider::class.java)
                            result.success(mgr.requestPinAppWidget(comp, null, null))
                        }
                    }
                    else -> result.notImplemented()
                }
            }

        // 动态桌面快捷方式通道（API 25+ ShortcutManager）
        MethodChannel(messenger, "boorunova/shortcuts")
            .setMethodCallHandler { call, result ->
                if (call.method != "setDynamicShortcuts") {
                    result.notImplemented()
                    return@setMethodCallHandler
                }
                val rawItems = call.argument<List<*>>("items") ?: emptyList<Any>()
                try {
                    val sm = getSystemService(ShortcutManager::class.java)
                    if (sm != null) {
                        val shortcuts = rawItems.take(4).mapNotNull { raw ->
                            val m = raw as? Map<*, *> ?: return@mapNotNull null
                            val id = m["id"]?.toString()?.trim() ?: return@mapNotNull null
                            val shortLabel = m["shortLabel"]?.toString()?.trim() ?: return@mapNotNull null
                            val longLabel = m["longLabel"]?.toString()?.trim() ?: shortLabel
                            val uri = m["uri"]?.toString()?.trim() ?: return@mapNotNull null
                            if (id.isEmpty() || shortLabel.isEmpty() || uri.isEmpty()) return@mapNotNull null
                            val launch = Intent(this, MainActivity::class.java).apply {
                                action = Intent.ACTION_VIEW
                                data = Uri.parse(uri)
                            }
                            ShortcutInfo.Builder(this, id)
                                .setShortLabel(shortLabel)
                                .setLongLabel(longLabel)
                                .setIcon(Icon.createWithResource(this, R.mipmap.ic_launcher))
                                .setIntent(launch)
                                .build()
                        }
                        sm.dynamicShortcuts = shortcuts
                    }
                    result.success(null)
                } catch (e: Exception) {
                    result.error("SHORTCUT_ERROR", e.message, null)
                }
            }

        // Android 13+ 分应用语言同步通道（LocaleManager）
        MethodChannel(messenger, "boorunova/locale")
            .setMethodCallHandler { call, result ->
                when (call.method) {
                    "setAppLocale" -> {
                        val tag = call.argument<String>("localeTag")?.trim() ?: ""
                        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.TIRAMISU) {
                            try {
                                val lm = getSystemService(LocaleManager::class.java)
                                lm?.applicationLocales = if (tag.isEmpty()) {
                                    LocaleList.getEmptyLocaleList()
                                } else {
                                    LocaleList.forLanguageTags(tag)
                                }
                            } catch (_: Exception) {
                            }
                        }
                        result.success(null)
                    }
                    "getAppLocale" -> {
                        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.TIRAMISU) {
                            val lm = getSystemService(LocaleManager::class.java)
                            val locales = lm?.applicationLocales
                            val first = if (locales != null && !locales.isEmpty) {
                                locales.get(0)?.toLanguageTag()
                            } else {
                                null
                            }
                            result.success(first)
                        } else {
                            result.success(null)
                        }
                    }
                    else -> result.notImplemented()
                }
            }
    }

    override fun onNewIntent(intent: Intent) {
        super.onNewIntent(intent)
        setIntent(intent)
        val sink = intentEventSink ?: return
        extractIntentPayload(intent) { payload ->
            if (payload != null) {
                runOnUiThread { sink.success(payload) }
            }
        }
    }

    override fun onPictureInPictureModeChanged(
        isInPictureInPictureMode: Boolean,
        newConfig: Configuration,
    ) {
        super.onPictureInPictureModeChanged(isInPictureInPictureMode, newConfig)
        pipEventSink?.success(isInPictureInPictureMode)
    }

    override fun onDestroy() {
        bgExecutor.shutdown()
        super.onDestroy()
    }

    private fun isPipSupported(): Boolean {
        return Build.VERSION.SDK_INT >= Build.VERSION_CODES.O &&
            packageManager.hasSystemFeature(PackageManager.FEATURE_PICTURE_IN_PICTURE)
    }

    private fun buildPipParams(
        width: Int,
        height: Int,
        autoEnter: Boolean?,
    ): PictureInPictureParams {
        val safeW = width.coerceAtLeast(1)
        val safeH = height.coerceAtLeast(1)
        val ratio = safeW.toDouble() / safeH.toDouble()
        // Android PiP 要求宽高比落在 [1/2.39, 2.39]，超界会抛 IllegalArgumentException
        val clamped = when {
            ratio < 0.42 -> Rational(42, 100)
            ratio > 2.38 -> Rational(238, 100)
            else -> Rational(safeW, safeH)
        }
        val builder = PictureInPictureParams.Builder().setAspectRatio(clamped)
        if (autoEnter != null && Build.VERSION.SDK_INT >= Build.VERSION_CODES.S) {
            builder.setAutoEnterEnabled(autoEnter)
        }
        return builder.build()
    }

    private fun extractIntentPayload(
        source: Intent?,
        onDone: (Map<String, Any?>?) -> Unit,
    ) {
        if (source == null) {
            onDone(null)
            return
        }
        val action = source.action
        val mime = source.type
        if (action == Intent.ACTION_SEND && mime != null && mime.startsWith("image/")) {
            val uri = readStreamUri(source)
            if (uri == null) {
                onDone(null)
                return
            }
            bgExecutor.execute {
                val copied = copyIncomingImageToCache(uri, mime)
                if (copied == null) {
                    onDone(null)
                } else {
                    onDone(
                        mapOf(
                            "type" to "image",
                            "filePath" to copied.absolutePath,
                            "mimeType" to mime,
                        ),
                    )
                }
            }
            return
        }
        if (action == Intent.ACTION_SEND && mime == "text/plain") {
            val text = source.getStringExtra(Intent.EXTRA_TEXT)?.trim()
            if (text.isNullOrEmpty()) {
                onDone(null)
            } else {
                onDone(mapOf("type" to "text", "text" to text))
            }
            return
        }
        if (action == Intent.ACTION_VIEW) {
            val url = source.dataString?.trim()
            if (url.isNullOrEmpty()) {
                onDone(null)
            } else {
                onDone(mapOf("type" to "url", "url" to url))
            }
            return
        }
        onDone(null)
    }

    @Suppress("DEPRECATION")
    private fun readStreamUri(intent: Intent): Uri? {
        return if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.TIRAMISU) {
            intent.getParcelableExtra(Intent.EXTRA_STREAM, Uri::class.java)
        } else {
            intent.getParcelableExtra(Intent.EXTRA_STREAM)
        }
    }

    private fun copyIncomingImageToCache(uri: Uri, mimeType: String): File? {
        val maxBytes = 25L * 1024L * 1024L
        val ext = when {
            mimeType.contains("png") -> "png"
            mimeType.contains("webp") -> "webp"
            mimeType.contains("gif") -> "gif"
            else -> "jpg"
        }
        return try {
            val dir = File(cacheDir, "shared_incoming")
            if (!dir.exists()) dir.mkdirs()
            val out = File(dir, "incoming_${System.currentTimeMillis()}.$ext")
            var total = 0L
            contentResolver.openInputStream(uri)?.use { input ->
                FileOutputStream(out).use { output ->
                    val buf = ByteArray(16 * 1024)
                    while (true) {
                        val read = input.read(buf)
                        if (read <= 0) break
                        total += read
                        if (total > maxBytes) {
                            out.delete()
                            return null
                        }
                        output.write(buf, 0, read)
                    }
                }
            } ?: return null
            if (total <= 0L) {
                out.delete()
                null
            } else {
                out
            }
        } catch (_: Exception) {
            null
        }
    }

    private fun scaleCopyToJpeg(src: File, dst: File, maxDim: Int): Boolean {
        return try {
            val bounds = BitmapFactory.Options().apply { inJustDecodeBounds = true }
            BitmapFactory.decodeFile(src.absolutePath, bounds)
            if (bounds.outWidth <= 0 || bounds.outHeight <= 0) return false
            var sampleSize = 1
            val maxSide = maxOf(bounds.outWidth, bounds.outHeight)
            while (maxSide / (sampleSize * 2) >= maxDim) {
                sampleSize *= 2
            }
            val opts = BitmapFactory.Options().apply {
                inSampleSize = sampleSize
                inPreferredConfig = Bitmap.Config.RGB_565
            }
            val bmp = BitmapFactory.decodeFile(src.absolutePath, opts) ?: return false
            try {
                FileOutputStream(dst).use { fos ->
                    bmp.compress(Bitmap.CompressFormat.JPEG, 86, fos)
                }
            } finally {
                bmp.recycle()
            }
            dst.exists() && dst.length() > 0
        } catch (_: Exception) {
            false
        }
    }
}
