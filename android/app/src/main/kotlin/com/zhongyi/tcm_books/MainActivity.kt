package com.zhongyi.tcm_books

import android.app.Activity
import android.content.ContentValues
import android.content.Intent
import android.os.Build
import android.os.Environment
import android.provider.MediaStore
import android.provider.Settings
import android.speech.RecognitionService
import android.speech.RecognizerIntent
import android.speech.SpeechRecognizer
import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel
import java.io.File
import java.util.Locale

class MainActivity : FlutterActivity() {
    private val channel = "com.zhongyi.tcm_books/export"
    private val speechChannel = "com.zhongyi.tcm_books/speech"
    private val speechRequestCode = 8921
    private var pendingSpeechResult: MethodChannel.Result? = null

    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, channel)
            .setMethodCallHandler { call, result ->
                if (call.method == "saveToDownloads") {
                    val name = call.argument<String>("name") ?: "export"
                    val mime = call.argument<String>("mime") ?: "application/octet-stream"
                    val bytes = call.argument<ByteArray>("bytes")
                    if (bytes == null) {
                        result.error("ARGS", "缺少文件内容", null)
                        return@setMethodCallHandler
                    }
                    try {
                        result.success(saveFile(name, mime, bytes))
                    } catch (e: Exception) {
                        result.error("SAVE", e.message ?: "保存失败", null)
                    }
                } else {
                    result.notImplemented()
                }
            }
        // 系统语音输入兜底（Android 7+ 通用 RecognizerIntent，兼容无内嵌识别服务的老机型）
        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, speechChannel)
            .setMethodCallHandler { call, result ->
                when (call.method) {
                    "startSystemSpeech" -> startSystemSpeech(result)
                    "speechSupport" -> result.success(speechSupport())
                    else -> result.notImplemented()
                }
            }
    }

    /// 返回本机语音识别能力，供 Flutter 侧选择内嵌识别、系统语音弹窗或输入法语音输入：
    /// 华为/荣耀等机型避免内嵌 SpeechRecognizer 兼容问题，优先引导系统弹窗或键盘语音输入。
    private fun speechSupport(): Map<String, Any> {
        val maker = "${Build.MANUFACTURER} ${Build.BRAND}".lowercase(Locale.ROOT)
        val preferSystem = maker.contains("huawei") ||
            maker.contains("honor") ||
            maker.contains("harmony")
        val recognizerAvailable = try {
            SpeechRecognizer.isRecognitionAvailable(this)
        } catch (t: Throwable) {
            false
        }
        val activityCount = try {
            packageManager.queryIntentActivities(
                Intent(RecognizerIntent.ACTION_RECOGNIZE_SPEECH),
                0,
            ).size
        } catch (t: Throwable) {
            0
        }
        val serviceCount = try {
            packageManager.queryIntentServices(
                Intent(RecognitionService.SERVICE_INTERFACE),
                0,
            ).size
        } catch (t: Throwable) {
            0
        }
        val defaultIme = try {
            Settings.Secure.getString(
                contentResolver,
                Settings.Secure.DEFAULT_INPUT_METHOD,
            ) ?: ""
        } catch (t: Throwable) {
            ""
        }
        return mapOf(
            "preferSystem" to preferSystem,
            "recognizerAvailable" to recognizerAvailable,
            "intentAvailable" to (activityCount > 0),
            "activityCount" to activityCount,
            "serviceCount" to serviceCount,
            "defaultIme" to defaultIme,
            "manufacturer" to Build.MANUFACTURER,
            "model" to Build.MODEL,
        )
    }

    private fun startSystemSpeech(result: MethodChannel.Result) {
        if (pendingSpeechResult != null) {
            result.error("BUSY", "系统语音输入正在使用中", null)
            return
        }
        val intent = Intent(RecognizerIntent.ACTION_RECOGNIZE_SPEECH).apply {
            putExtra(
                RecognizerIntent.EXTRA_LANGUAGE_MODEL,
                RecognizerIntent.LANGUAGE_MODEL_FREE_FORM,
            )
            putExtra(RecognizerIntent.EXTRA_LANGUAGE, "zh-CN")
            putExtra(RecognizerIntent.EXTRA_PROMPT, "请说话，识别结果将填入笔记")
            putExtra(RecognizerIntent.EXTRA_MAX_RESULTS, 1)
            putExtra(RecognizerIntent.EXTRA_PARTIAL_RESULTS, false)
            putExtra(RecognizerIntent.EXTRA_CALLING_PACKAGE, packageName)
        }
        try {
            pendingSpeechResult = result
            @Suppress("DEPRECATION")
            startActivityForResult(intent, speechRequestCode)
        } catch (t: Throwable) {
            pendingSpeechResult = null
            result.error("UNAVAILABLE", "当前手机没有可用的系统语音输入服务", null)
        }
    }

    @Deprecated("Deprecated in Java")
    override fun onActivityResult(requestCode: Int, resultCode: Int, data: Intent?) {
        if (requestCode == speechRequestCode) {
            val pending = pendingSpeechResult
            pendingSpeechResult = null
            if (pending != null) {
                val text = data
                    ?.getStringArrayListExtra(RecognizerIntent.EXTRA_RESULTS)
                    ?.firstOrNull()
                if (resultCode == Activity.RESULT_OK && !text.isNullOrBlank()) {
                    pending.success(text)
                } else {
                    pending.success(null)
                }
            }
            return
        }
        super.onActivityResult(requestCode, resultCode, data)
    }

    override fun onDestroy() {
        pendingSpeechResult?.error("CANCELLED", "页面已关闭", null)
        pendingSpeechResult = null
        super.onDestroy()
    }

    private fun saveFile(name: String, mime: String, bytes: ByteArray): String {
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.Q) {
            val isImage = mime.startsWith("image/")
            val collection = if (isImage) {
                MediaStore.Images.Media.EXTERNAL_CONTENT_URI
            } else {
                MediaStore.Downloads.EXTERNAL_CONTENT_URI
            }
            val relative = if (isImage) {
                Environment.DIRECTORY_PICTURES + "/岐黄古籍"
            } else {
                Environment.DIRECTORY_DOWNLOADS + "/岐黄古籍"
            }
            val values = ContentValues().apply {
                put(MediaStore.MediaColumns.DISPLAY_NAME, name)
                put(MediaStore.MediaColumns.MIME_TYPE, mime)
                put(MediaStore.MediaColumns.RELATIVE_PATH, relative)
                put(MediaStore.MediaColumns.IS_PENDING, 1)
            }
            val resolver = contentResolver
            val uri = resolver.insert(collection, values)
                ?: throw IllegalStateException("无法创建文件")
            resolver.openOutputStream(uri)?.use { it.write(bytes) }
                ?: throw IllegalStateException("无法写入文件")
            values.clear()
            values.put(MediaStore.MediaColumns.IS_PENDING, 0)
            resolver.update(uri, values, null, null)
            return if (isImage) "图片/岐黄古籍/$name" else "下载/岐黄古籍/$name"
        }
        // Android 9 及以下：写入应用外部目录，无需额外权限
        val base = getExternalFilesDir(null) ?: filesDir
        val dir = File(base, "岐黄古籍")
        if (!dir.exists()) dir.mkdirs()
        val file = File(dir, name)
        file.writeBytes(bytes)
        return file.absolutePath
    }
}
