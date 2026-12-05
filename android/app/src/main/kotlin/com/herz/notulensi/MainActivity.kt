package com.herz.notulensi

import android.app.Activity
import android.content.ContentValues
import android.content.Intent
import android.media.MediaCodec
import android.media.MediaCodecInfo
import android.media.MediaExtractor
import android.media.MediaFormat
import android.media.MediaMetadataRetriever
import android.media.MediaMuxer
import android.media.MediaPlayer
import android.media.audiofx.LoudnessEnhancer
import android.net.Uri
import android.os.Build
import android.os.Environment
import android.provider.MediaStore
import android.provider.OpenableColumns
import android.view.WindowManager
import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel
import java.io.BufferedInputStream
import java.io.File
import java.io.FileInputStream
import java.io.FileOutputStream
import java.io.RandomAccessFile
import java.nio.ByteBuffer
import java.nio.ByteOrder

class MainActivity : FlutterActivity() {
    private val RECORDING_CHANNEL = "com.herz.notulensi/recording"
    private val FILES_CHANNEL = "com.herz.notulensi/files"
    private val PLAYER_CHANNEL = "com.herz.notulensi/audio_player"

    private val REQ_PICK_AUDIO = 4091
    private val REQ_PICK_BACKUP = 4092
    private var pendingAudioPickResult: MethodChannel.Result? = null
    private var pendingAudioDestDir: String? = null
    private var pendingBackupPickResult: MethodChannel.Result? = null

    private var mediaPlayer: MediaPlayer? = null
    private var loudnessEnhancer: LoudnessEnhancer? = null
    private var loadedAudioPath: String? = null
    private var currentPlaybackSpeed: Float = 1.0f
    private var boostEnabled: Boolean = false

    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)

        // 1. Recording Foreground Service & WakeLock Channel
        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, RECORDING_CHANNEL).setMethodCallHandler { call, result ->
            when (call.method) {
                "startRecordingService" -> {
                    window.addFlags(WindowManager.LayoutParams.FLAG_KEEP_SCREEN_ON)
                    val title = call.argument<String>("title")
                    val text = call.argument<String>("text")
                    val channelName = call.argument<String>("channelName")
                    val intent = Intent(this, RecordingForegroundService::class.java).apply {
                        action = RecordingForegroundService.ACTION_START
                        if (!title.isNullOrBlank()) putExtra(RecordingForegroundService.EXTRA_NOTIF_TITLE, title)
                        if (!text.isNullOrBlank()) putExtra(RecordingForegroundService.EXTRA_NOTIF_TEXT, text)
                        if (!channelName.isNullOrBlank()) putExtra(RecordingForegroundService.EXTRA_CHANNEL_NAME, channelName)
                    }
                    if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) {
                        startForegroundService(intent)
                    } else {
                        startService(intent)
                    }
                    result.success(true)
                }
                "stopRecordingService" -> {
                    window.clearFlags(WindowManager.LayoutParams.FLAG_KEEP_SCREEN_ON)
                    val intent = Intent(this, RecordingForegroundService::class.java).apply {
                        action = RecordingForegroundService.ACTION_STOP
                    }
                    startService(intent)
                    result.success(true)
                }
                else -> result.notImplemented()
            }
        }

        // 2. Files Channel (Save PDF/DOCX/Backup to Download, Open, Pick Audio/Backup)
        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, FILES_CHANNEL).setMethodCallHandler { call, result ->
            when (call.method) {
                "savePdfToDownloads" -> {
                    val filePath = call.argument<String>("filePath")
                    val fileName = call.argument<String>("fileName") ?: "Notulensi_HERZnote.pdf"
                    if (filePath.isNullOrEmpty()) {
                        result.error("INVALID_ARGS", "Path file PDF kosong", null)
                        return@setMethodCallHandler
                    }
                    try {
                        val savedUri = saveFileToDownloads(filePath, fileName, "application/pdf")
                        result.success(savedUri)
                    } catch (e: Exception) {
                        result.error("SAVE_ERROR", e.message ?: "Gagal menyimpan PDF ke Download", null)
                    }
                }
                "openPdfUri" -> {
                    val uriStr = call.argument<String>("uri")
                    val chooserTitle = call.argument<String>("chooserTitle") ?: "Open PDF with"
                    if (uriStr.isNullOrEmpty()) {
                        result.error("INVALID_ARGS", "URI file kosong", null)
                        return@setMethodCallHandler
                    }
                    try {
                        val uri = Uri.parse(uriStr)
                        val intent = Intent(Intent.ACTION_VIEW).apply {
                            setDataAndType(uri, "application/pdf")
                            addFlags(Intent.FLAG_GRANT_READ_URI_PERMISSION)
                            addFlags(Intent.FLAG_ACTIVITY_NEW_TASK)
                        }
                        startActivity(Intent.createChooser(intent, chooserTitle))
                        result.success(true)
                    } catch (e: Exception) {
                        result.error("OPEN_ERROR", e.message ?: "Tidak ada aplikasi pembuka PDF", null)
                    }
                }
                "saveDocxToDownloads" -> {
                    val filePath = call.argument<String>("filePath")
                    val fileName = call.argument<String>("fileName") ?: "Notulensi_HERZnote.docx"
                    if (filePath.isNullOrEmpty()) {
                        result.error("INVALID_ARGS", "Path file DOCX kosong", null)
                        return@setMethodCallHandler
                    }
                    try {
                        val savedUri = saveFileToDownloads(
                            filePath,
                            fileName,
                            "application/vnd.openxmlformats-officedocument.wordprocessingml.document"
                        )
                        result.success(savedUri)
                    } catch (e: Exception) {
                        result.error("SAVE_ERROR", e.message ?: "Gagal menyimpan Word (.docx) ke Download", null)
                    }
                }
                "openDocxUri" -> {
                    val uriStr = call.argument<String>("uri")
                    val chooserTitle = call.argument<String>("chooserTitle") ?: "Open Word document with"
                    if (uriStr.isNullOrEmpty()) {
                        result.error("INVALID_ARGS", "URI file kosong", null)
                        return@setMethodCallHandler
                    }
                    try {
                        val uri = Uri.parse(uriStr)
                        val intent = Intent(Intent.ACTION_VIEW).apply {
                            setDataAndType(
                                uri,
                                "application/vnd.openxmlformats-officedocument.wordprocessingml.document"
                            )
                            addFlags(Intent.FLAG_GRANT_READ_URI_PERMISSION)
                            addFlags(Intent.FLAG_ACTIVITY_NEW_TASK)
                        }
                        startActivity(Intent.createChooser(intent, chooserTitle))
                        result.success(true)
                    } catch (e: Exception) {
                        result.error("OPEN_ERROR", e.message ?: "Tidak ada aplikasi pembuka Word (.docx)", null)
                    }
                }
                "openExternalUrl" -> {
                    val urlStr = call.argument<String>("url")
                    if (urlStr.isNullOrEmpty() || (!urlStr.startsWith("https://") && !urlStr.startsWith("http://"))) {
                        result.error("INVALID_URL", "Alamat web tidak valid", null)
                        return@setMethodCallHandler
                    }
                    try {
                        val intent = Intent(Intent.ACTION_VIEW, Uri.parse(urlStr)).apply {
                            addFlags(Intent.FLAG_ACTIVITY_NEW_TASK)
                        }
                        startActivity(intent)
                        result.success(true)
                    } catch (e: Exception) {
                        result.error("OPEN_ERROR", e.message ?: "Tidak ada browser untuk membuka tautan", null)
                    }
                }
                "saveBackupToDownloads" -> {
                    val filePath = call.argument<String>("filePath")
                    val fileName = call.argument<String>("fileName") ?: "HERZnote_Backup.json"
                    if (filePath.isNullOrEmpty()) {
                        result.error("INVALID_ARGS", "Path file backup kosong", null)
                        return@setMethodCallHandler
                    }
                    try {
                        val savedUri = saveFileToDownloads(filePath, fileName, "application/json")
                        result.success(savedUri)
                    } catch (e: Exception) {
                        result.error("SAVE_ERROR", e.message ?: "Gagal menyimpan file backup", null)
                    }
                }
                "saveAudioToDownloads" -> {
                    val filePath = call.argument<String>("filePath")
                    val fileName = call.argument<String>("fileName") ?: "HERZnote_Audio.m4a"
                    val mimeType = call.argument<String>("mimeType") ?: "audio/mp4"
                    if (filePath.isNullOrEmpty()) {
                        result.error("INVALID_ARGS", "Path file audio kosong", null)
                        return@setMethodCallHandler
                    }
                    Thread {
                        try {
                            val savedUri = saveFileToDownloads(filePath, fileName, mimeType)
                            runOnUiThread { result.success(savedUri) }
                        } catch (e: Exception) {
                            runOnUiThread { result.error("SAVE_ERROR", e.message ?: "Gagal menyimpan file audio", null) }
                        }
                    }.start()
                }
                "pickBackupFile" -> {
                    if (pendingBackupPickResult != null) {
                        result.error("ALREADY_ACTIVE", "Pemilih file sedang terbuka", null)
                        return@setMethodCallHandler
                    }
                    pendingBackupPickResult = result
                    try {
                        val intent = Intent(Intent.ACTION_OPEN_DOCUMENT).apply {
                            addCategory(Intent.CATEGORY_OPENABLE)
                            type = "*/*"
                            putExtra(
                                Intent.EXTRA_MIME_TYPES,
                                arrayOf("application/json", "text/plain", "application/octet-stream", "*/*")
                            )
                        }
                        startActivityForResult(intent, REQ_PICK_BACKUP)
                    } catch (e: Exception) {
                        pendingBackupPickResult = null
                        result.error("PICK_ERROR", e.message ?: "Gagal membuka pemilih berkas cadangan", null)
                    }
                }
                "pickAudioFile" -> {
                    if (pendingAudioPickResult != null) {
                        result.error("ALREADY_ACTIVE", "Pemilih file sedang terbuka", null)
                        return@setMethodCallHandler
                    }
                    pendingAudioDestDir = call.argument<String>("destDir")
                    pendingAudioPickResult = result
                    try {
                        val intent = Intent(Intent.ACTION_OPEN_DOCUMENT).apply {
                            addCategory(Intent.CATEGORY_OPENABLE)
                            type = "audio/*"
                            putExtra(
                                Intent.EXTRA_MIME_TYPES,
                                arrayOf(
                                    "audio/*",
                                    "application/ogg",
                                    "audio/ogg",
                                    "audio/opus",
                                    "audio/mpeg",
                                    "audio/mp4",
                                    "audio/x-wav",
                                    "audio/wav"
                                )
                            )
                        }
                        startActivityForResult(intent, REQ_PICK_AUDIO)
                    } catch (e: Exception) {
                        pendingAudioPickResult = null
                        result.error("PICK_ERROR", e.message ?: "Gagal membuka pemilih audio", null)
                    }
                }
                "getAudioDuration" -> {
                    val path = call.argument<String>("path")
                    if (path.isNullOrEmpty()) {
                        result.success(0)
                        return@setMethodCallHandler
                    }
                    result.success(extractAudioDurationSeconds(path))
                }
                "splitAudio" -> {
                    val path = call.argument<String>("path")
                    val segmentSeconds = call.argument<Int>("segmentSeconds") ?: 2700
                    val outputDir = call.argument<String>("outputDir")
                    val forceRemux = call.argument<Boolean>("forceRemux") ?: false
                    if (path.isNullOrEmpty() || !File(path).exists()) {
                        result.error("INVALID_ARGS", "Berkas audio tidak ditemukan", null)
                        return@setMethodCallHandler
                    }
                    Thread {
                        try {
                            val chunks = splitAudioFile(path, segmentSeconds.coerceAtLeast(60), outputDir, forceRemux)
                            runOnUiThread { result.success(chunks) }
                        } catch (e: Exception) {
                            runOnUiThread { result.success(listOf(path)) }
                        }
                    }.start()
                }
                "compressWavToM4a" -> {
                    val wavPath = call.argument<String>("wavPath")
                    val outPath = call.argument<String>("outPath")
                    if (wavPath.isNullOrEmpty() || outPath.isNullOrEmpty() || !File(wavPath).exists()) {
                        result.success(null)
                        return@setMethodCallHandler
                    }
                    Thread {
                        val compressed = try {
                            compressWavToM4a(wavPath, outPath)
                        } catch (_: Exception) {
                            try { File(outPath).delete() } catch (_: Exception) {}
                            null
                        }
                        runOnUiThread { result.success(compressed) }
                    }.start()
                }
                "enhanceAudioIfQuiet" -> {
                    val srcPath = call.argument<String>("srcPath")
                    val outPath = call.argument<String>("outPath")
                    if (srcPath.isNullOrEmpty() || outPath.isNullOrEmpty() || !File(srcPath).exists()) {
                        result.success(null)
                        return@setMethodCallHandler
                    }
                    Thread {
                        val enhanced = try {
                            enhanceM4aIfQuiet(srcPath, outPath)
                        } catch (_: Exception) {
                            try { File(outPath).delete() } catch (_: Exception) {}
                            null
                        }
                        runOnUiThread { result.success(enhanced) }
                    }.start()
                }
                else -> result.notImplemented()
            }
        }

        // 3. Native Mini Audio Player Channel (Zero extra plugins, plays WAV/MP3/M4A/OGG/OPUS)
        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, PLAYER_CHANNEL).setMethodCallHandler { call, result ->
            when (call.method) {
                "play" -> {
                    val path = call.argument<String>("path")
                    val speedArg = call.argument<Double>("speed")
                    if (speedArg != null) {
                        currentPlaybackSpeed = speedArg.toFloat().coerceIn(0.5f, 2.5f)
                    }
                    if (path.isNullOrEmpty()) {
                        result.error("INVALID_PATH", "Path audio kosong", null)
                        return@setMethodCallHandler
                    }
                    try {
                        if (mediaPlayer == null || loadedAudioPath != path) {
                            releasePlayer()
                            val mp = MediaPlayer()
                            mp.setDataSource(path)
                            mp.prepare()
                            mediaPlayer = mp
                            loadedAudioPath = path
                            try {
                                val enhancer = LoudnessEnhancer(mp.audioSessionId)
                                enhancer.setTargetGain(1200) // +12 dB penguatan aman untuk suara pelan
                                enhancer.enabled = boostEnabled
                                loudnessEnhancer = enhancer
                            } catch (_: Exception) {
                                loudnessEnhancer = null
                            }
                        }
                        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.M) {
                            mediaPlayer?.let { mp ->
                                mp.playbackParams = mp.playbackParams.setSpeed(currentPlaybackSpeed)
                            }
                        }
                        if (mediaPlayer?.isPlaying != true) {
                            mediaPlayer?.start()
                        }
                        result.success(getPlayerStatus())
                    } catch (e: Exception) {
                        releasePlayer()
                        result.error("PLAY_ERROR", e.message ?: "Gagal memutar audio", null)
                    }
                }
                "setBoost" -> {
                    boostEnabled = call.argument<Boolean>("boost") ?: false
                    try {
                        loudnessEnhancer?.let { enh ->
                            enh.setTargetGain(1200)
                            enh.enabled = boostEnabled
                        }
                    } catch (_: Exception) {}
                    result.success(getPlayerStatus())
                }
                "setSpeed" -> {
                    val speedArg = call.argument<Double>("speed") ?: 1.0
                    currentPlaybackSpeed = speedArg.toFloat().coerceIn(0.5f, 2.5f)
                    try {
                        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.M) {
                            mediaPlayer?.let { mp ->
                                val wasPlaying = mp.isPlaying
                                mp.playbackParams = mp.playbackParams.setSpeed(currentPlaybackSpeed)
                                if (!wasPlaying && mp.isPlaying) {
                                    mp.pause()
                                }
                            }
                        }
                        result.success(getPlayerStatus())
                    } catch (e: Exception) {
                        result.success(getPlayerStatus())
                    }
                }
                "pause" -> {
                    try {
                        if (mediaPlayer?.isPlaying == true) {
                            mediaPlayer?.pause()
                        }
                        result.success(getPlayerStatus())
                    } catch (e: Exception) {
                        result.success(getPlayerStatus())
                    }
                }
                "seek" -> {
                    val posMs = call.argument<Int>("positionMs") ?: 0
                    try {
                        mediaPlayer?.seekTo(posMs)
                        result.success(getPlayerStatus())
                    } catch (e: Exception) {
                        result.success(getPlayerStatus())
                    }
                }
                "getStatus" -> {
                    result.success(getPlayerStatus())
                }
                "stop" -> {
                    releasePlayer()
                    result.success(true)
                }
                else -> result.notImplemented()
            }
        }
    }

    private fun getPlayerStatus(): Map<String, Any> {
        val mp = mediaPlayer ?: return mapOf("isPlaying" to false, "positionMs" to 0, "durationMs" to 0, "isBoosted" to boostEnabled)
        return try {
            mapOf(
                "isPlaying" to mp.isPlaying,
                "positionMs" to mp.currentPosition,
                "durationMs" to mp.duration,
                "isBoosted" to boostEnabled
            )
        } catch (_: Exception) {
            mapOf("isPlaying" to false, "positionMs" to 0, "durationMs" to 0, "isBoosted" to boostEnabled)
        }
    }

    private fun releasePlayer() {
        try {
            loudnessEnhancer?.release()
        } catch (_: Exception) {}
        loudnessEnhancer = null
        try {
            mediaPlayer?.stop()
        } catch (_: Exception) {}
        try {
            mediaPlayer?.release()
        } catch (_: Exception) {}
        mediaPlayer = null
        loadedAudioPath = null
    }

    override fun onDestroy() {
        releasePlayer()
        super.onDestroy()
    }

    override fun onActivityResult(requestCode: Int, resultCode: Int, data: Intent?) {
        super.onActivityResult(requestCode, resultCode, data)
        if (requestCode == REQ_PICK_AUDIO) {
            val callback = pendingAudioPickResult
            val destDirStr = pendingAudioDestDir
            pendingAudioPickResult = null
            pendingAudioDestDir = null

            if (callback == null) return

            if (resultCode != Activity.RESULT_OK || data?.data == null) {
                callback.success(null)
                return
            }

            val uri = data.data!!
            try {
                val displayName = queryDisplayName(uri) ?: "audio_import.m4a"
                val ext = extractExtension(displayName)
                val targetDir = if (!destDirStr.isNullOrEmpty()) File(destDirStr) else File(filesDir, "recordings")
                if (!targetDir.exists()) targetDir.mkdirs()

                val destFile = File(targetDir, "import_${System.currentTimeMillis()}$ext")
                contentResolver.openInputStream(uri)?.use { input ->
                    FileOutputStream(destFile).use { output ->
                        input.copyTo(output)
                    }
                } ?: throw Exception("Tidak dapat membaca file audio yang dipilih")

                val durationSec = extractAudioDurationSeconds(destFile.absolutePath)
                callback.success(
                    mapOf(
                        "path" to destFile.absolutePath,
                        "name" to displayName,
                        "durationSeconds" to durationSec
                    )
                )
            } catch (e: Exception) {
                callback.error("IMPORT_ERROR", e.message ?: "Gagal mengimpor file audio", null)
            }
        } else if (requestCode == REQ_PICK_BACKUP) {
            val callback = pendingBackupPickResult
            pendingBackupPickResult = null

            if (callback == null) return

            if (resultCode != Activity.RESULT_OK || data?.data == null) {
                callback.success(null)
                return
            }

            val uri = data.data!!
            try {
                val jsonString = contentResolver.openInputStream(uri)?.use { stream ->
                    stream.bufferedReader(Charsets.UTF_8).use { it.readText() }
                }
                callback.success(jsonString)
            } catch (e: Exception) {
                callback.error("BACKUP_READ_ERROR", e.message ?: "Gagal membaca berkas cadangan", null)
            }
        }
    }

    private fun queryDisplayName(uri: Uri): String? {
        return try {
            contentResolver.query(uri, arrayOf(OpenableColumns.DISPLAY_NAME), null, null, null)?.use { cursor ->
                if (cursor.moveToFirst()) cursor.getString(0) else null
            }
        } catch (_: Exception) {
            null
        }
    }

    private fun extractExtension(name: String): String {
        val dot = name.lastIndexOf('.')
        if (dot != -1 && dot < name.length - 1) {
            val ext = name.substring(dot).lowercase()
            if (ext.length in 2..6) return ext
        }
        return ".m4a"
    }

    private fun extractAudioDurationSeconds(filePath: String): Int {
        val retriever = MediaMetadataRetriever()
        return try {
            retriever.setDataSource(filePath)
            val durStr = retriever.extractMetadata(MediaMetadataRetriever.METADATA_KEY_DURATION)
            val durMs = durStr?.toLongOrNull() ?: 0L
            (durMs / 1000L).toInt().coerceAtLeast(1)
        } catch (_: Exception) {
            0
        } finally {
            try {
                retriever.release()
            } catch (_: Exception) {}
        }
    }

    private fun saveFileToDownloads(sourcePath: String, fileName: String, mimeType: String = "application/pdf"): String {
        val sourceFile = File(sourcePath)
        if (!sourceFile.exists()) {
            throw Exception("Berkas sumber tidak ditemukan: $sourcePath")
        }

        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.Q) {
            val resolver = applicationContext.contentResolver

            // Hapus berkas lama jika ada yang bernama sama persis agar langsung menimpa (replace),
            // sehingga tidak menumpuk berkas duplikat dengan akhiran (1), (2), (3) di folder Download.
            try {
                val projection = arrayOf(MediaStore.Downloads._ID)
                val selection = "${MediaStore.Downloads.DISPLAY_NAME} = ?"
                val selectionArgs = arrayOf(fileName)
                resolver.query(MediaStore.Downloads.EXTERNAL_CONTENT_URI, projection, selection, selectionArgs, null)?.use { cursor ->
                    while (cursor.moveToNext()) {
                        val id = cursor.getLong(cursor.getColumnIndexOrThrow(MediaStore.Downloads._ID))
                        val existingUri = Uri.withAppendedPath(MediaStore.Downloads.EXTERNAL_CONTENT_URI, id.toString())
                        resolver.delete(existingUri, null, null)
                    }
                }
            } catch (_: Exception) {}

            val contentValues = ContentValues().apply {
                put(MediaStore.Downloads.DISPLAY_NAME, fileName)
                put(MediaStore.Downloads.MIME_TYPE, mimeType)
                put(MediaStore.Downloads.RELATIVE_PATH, Environment.DIRECTORY_DOWNLOADS)
                put(MediaStore.Downloads.IS_PENDING, 1)
            }
            val uri = resolver.insert(MediaStore.Downloads.EXTERNAL_CONTENT_URI, contentValues)
                ?: throw Exception("Gagal membuat berkas di folder Download")

            resolver.openOutputStream(uri)?.use { out ->
                FileInputStream(sourceFile).use { input ->
                    input.copyTo(out)
                }
            } ?: throw Exception("Gagal menulis data berkas")

            contentValues.clear()
            contentValues.put(MediaStore.Downloads.IS_PENDING, 0)
            resolver.update(uri, contentValues, null, null)

            return uri.toString()
        } else {
            @Suppress("DEPRECATION")
            val downloadsDir = Environment.getExternalStoragePublicDirectory(Environment.DIRECTORY_DOWNLOADS)
            if (!downloadsDir.exists()) downloadsDir.mkdirs()
            val destFile = File(downloadsDir, fileName)
            sourceFile.copyTo(destFile, overwrite = true)
            return Uri.fromFile(destFile).toString()
        }
    }

    private fun splitAudioFile(path: String, segmentSeconds: Int, outputDirPath: String?, forceRemux: Boolean = false): List<String> {
        val sourceFile = File(path)
        if (!sourceFile.exists()) return listOf(path)

        val durationSec = extractAudioDurationSeconds(path)
        val fileSize = sourceFile.length()
        if (!forceRemux && durationSec in 1..segmentSeconds && fileSize < 90L * 1024L * 1024L) {
            return listOf(path)
        }

        val outDir = if (!outputDirPath.isNullOrEmpty()) {
            File(outputDirPath)
        } else {
            File(cacheDir, "audio_chunks_${System.currentTimeMillis()}")
        }
        if (!outDir.exists()) outDir.mkdirs()

        val lower = path.lowercase()
        if (lower.endsWith(".wav")) {
            val wavChunks = splitWavFile(sourceFile, segmentSeconds, outDir)
            if (wavChunks.isNotEmpty()) return wavChunks
        }

        if (lower.endsWith(".m4a") || lower.endsWith(".mp4") || lower.endsWith(".aac")) {
            val muxed = splitWithMediaMuxer(sourceFile, segmentSeconds, outDir, forceRemux)
            if (muxed.isNotEmpty()) return muxed
        }

        if (lower.endsWith(".mp3") && durationSec > segmentSeconds) {
            val mp3Chunks = splitByFileSizeProportional(sourceFile, durationSec, segmentSeconds, outDir, ".mp3")
            if (mp3Chunks.isNotEmpty()) return mp3Chunks
        }

        // Coba MediaMuxer sebagai fallback umum untuk kontainer lain yang didukung
        val genericMuxed = splitWithMediaMuxer(sourceFile, segmentSeconds, outDir, forceRemux)
        if (genericMuxed.isNotEmpty()) return genericMuxed

        return listOf(path)
    }

    private data class WavMetadata(
        val audioFormat: Int,
        val numChannels: Int,
        val sampleRate: Int,
        val byteRate: Int,
        val blockAlign: Int,
        val bitsPerSample: Int,
        val dataOffset: Long,
        val dataSize: Long
    )

    private fun parseWavMetadata(raf: RandomAccessFile): WavMetadata? {
        if (raf.length() <= 44L) return null
        val riff = ByteArray(12)
        raf.readFully(riff)
        val riffId = String(riff, 0, 4, Charsets.US_ASCII)
        val waveId = String(riff, 8, 4, Charsets.US_ASCII)
        if (riffId != "RIFF" || waveId != "WAVE") return null

        var audioFormat = 1
        var numChannels = 1
        var sampleRate = 16000
        var byteRate = 32000
        var blockAlign = 2
        var bitsPerSample = 16
        var dataOffset = -1L
        var dataSize = 0L

        var pos = 12L
        val chunkHeader = ByteArray(8)
        while (pos + 8L <= raf.length()) {
            raf.seek(pos)
            raf.readFully(chunkHeader)
            val id = String(chunkHeader, 0, 4, Charsets.US_ASCII)
            val size = ByteBuffer.wrap(chunkHeader, 4, 4).order(ByteOrder.LITTLE_ENDIAN).int.toLong() and 0xFFFFFFFFL
            if (id == "fmt " && size >= 16L) {
                val fmt = ByteArray(16)
                raf.readFully(fmt)
                val bb = ByteBuffer.wrap(fmt).order(ByteOrder.LITTLE_ENDIAN)
                audioFormat = bb.short.toInt() and 0xFFFF
                numChannels = bb.short.toInt() and 0xFFFF
                sampleRate = bb.int
                byteRate = bb.int
                blockAlign = bb.short.toInt() and 0xFFFF
                bitsPerSample = bb.short.toInt() and 0xFFFF
            } else if (id == "data") {
                dataOffset = pos + 8L
                dataSize = minOf(size, raf.length() - dataOffset)
                break
            }
            val paddedSize = if (size % 2L == 1L) size + 1L else size
            pos += 8L + paddedSize
        }

        if (dataOffset < 0 || dataSize <= 0 || byteRate <= 0) return null
        return WavMetadata(audioFormat, numChannels, sampleRate, byteRate, blockAlign, bitsPerSample, dataOffset, dataSize)
    }

    /**
     * Noise-gated Soft AGC + Soft Limiter untuk mengangkat suara rapat pelan secara halus
     * sekaligus menahan lonjakan suara keras mendadak agar tidak pecah/clipping.
     */
    private class SoftAgcLimiter(
        private val targetRms: Double = 0.16,
        private val maxGain: Double = 5.5,       // maks ~+14.8 dB
        private val noiseGateRms: Double = 0.004 // ~-48 dBFS: hening/desis tidak diangkat
    ) {
        private var currentGain: Double = 1.0

        fun processMonoPcm16(pcmBytes: ByteArray, length: Int) {
            val sampleCount = length / 2
            if (sampleCount <= 0) return

            val bb = ByteBuffer.wrap(pcmBytes, 0, sampleCount * 2).order(ByteOrder.LITTLE_ENDIAN)
            var sumSq = 0.0
            for (i in 0 until sampleCount) {
                val s = bb.getShort(i * 2) / 32768.0
                sumSq += s * s
            }
            val rms = kotlin.math.sqrt(sumSq / sampleCount)

            val desiredGain = if (rms < noiseGateRms) {
                1.0
            } else {
                (targetRms / kotlin.math.max(rms, 0.012)).coerceIn(1.0, maxGain)
            }

            // Smooth attack/release per buffer agar tidak terasa pumping
            val alpha = if (desiredGain < currentGain) 0.18 else 0.04
            currentGain += alpha * (desiredGain - currentGain)

            for (i in 0 until sampleCount) {
                val x = (bb.getShort(i * 2) / 32768.0) * currentGain
                val absX = kotlin.math.abs(x)
                val limited = if (absX <= 0.75) {
                    x
                } else {
                    val compressed = 0.75 + 0.23 * kotlin.math.tanh((absX - 0.75) / 0.23)
                    if (x >= 0) compressed else -compressed
                }
                val outSample = (limited * 32767.0).toInt().coerceIn(-32768, 32767).toShort()
                bb.putShort(i * 2, outSample)
            }
        }
    }

    private fun readFullyFromStream(bis: BufferedInputStream, dest: ByteArray, length: Int): Int {
        var total = 0
        while (total < length) {
            val read = bis.read(dest, total, length - total)
            if (read <= 0) break
            total += read
        }
        return total
    }

    private fun compressWavToM4a(wavPath: String, outPath: String): String? {
        val wavFile = File(wavPath)
        val outFile = File(outPath)
        outFile.parentFile?.let { if (!it.exists()) it.mkdirs() }
        if (outFile.exists()) outFile.delete()

        var codec: MediaCodec? = null
        var muxer: MediaMuxer? = null
        var muxerStarted = false

        try {
            val meta = RandomAccessFile(wavFile, "r").use { raf -> parseWavMetadata(raf) } ?: return null
            if (meta.audioFormat != 1 || meta.bitsPerSample != 16 || meta.numChannels !in 1..2 || meta.sampleRate !in 8000..48000) {
                return null
            }

            val targetBitRate = if (meta.sampleRate >= 44100) 48000 else 32000
            val format = MediaFormat.createAudioFormat(MediaFormat.MIMETYPE_AUDIO_AAC, meta.sampleRate, 1).apply {
                setInteger(MediaFormat.KEY_AAC_PROFILE, MediaCodecInfo.CodecProfileLevel.AACObjectLC)
                setInteger(MediaFormat.KEY_BIT_RATE, targetBitRate)
                setInteger(MediaFormat.KEY_MAX_INPUT_SIZE, 16384)
            }

            val activeCodec = MediaCodec.createEncoderByType(MediaFormat.MIMETYPE_AUDIO_AAC)
            codec = activeCodec
            activeCodec.configure(format, null, null, MediaCodec.CONFIGURE_FLAG_ENCODE)
            activeCodec.start()

            val activeMuxer = MediaMuxer(outFile.absolutePath, MediaMuxer.OutputFormat.MUXER_OUTPUT_MPEG_4)
            muxer = activeMuxer
            var trackIndex = -1
            var lastPtsUs = 0L

            val bufferInfo = MediaCodec.BufferInfo()
            val agcLimiter = SoftAgcLimiter()
            var bytesRemaining = meta.dataSize
            var totalMonoSamplesFed = 0L
            var eosSent = false
            var eosReceived = false

            BufferedInputStream(FileInputStream(wavFile), 256 * 1024).use { bis ->
                var toSkip = meta.dataOffset
                while (toSkip > 0L) {
                    val skipped = bis.skip(toSkip)
                    if (skipped <= 0L) {
                        if (bis.read() == -1) break
                        toSkip--
                    } else {
                        toSkip -= skipped
                    }
                }

                fun drainOutput(timeoutUs: Long) {
                    while (true) {
                        val outIdx = activeCodec.dequeueOutputBuffer(bufferInfo, timeoutUs)
                        if (outIdx == MediaCodec.INFO_TRY_AGAIN_LATER) {
                            break
                        } else if (outIdx == MediaCodec.INFO_OUTPUT_FORMAT_CHANGED) {
                            if (!muxerStarted) {
                                trackIndex = activeMuxer.addTrack(activeCodec.outputFormat)
                                activeMuxer.start()
                                muxerStarted = true
                            }
                        } else if (outIdx >= 0) {
                            val encodedBuf = activeCodec.getOutputBuffer(outIdx)
                            if (encodedBuf != null && bufferInfo.size > 0 && muxerStarted && (bufferInfo.flags and MediaCodec.BUFFER_FLAG_CODEC_CONFIG) == 0) {
                                encodedBuf.position(bufferInfo.offset)
                                encodedBuf.limit(bufferInfo.offset + bufferInfo.size)
                                if (bufferInfo.presentationTimeUs < lastPtsUs) {
                                    bufferInfo.presentationTimeUs = lastPtsUs
                                }
                                lastPtsUs = bufferInfo.presentationTimeUs
                                activeMuxer.writeSampleData(trackIndex, encodedBuf, bufferInfo)
                            }
                            activeCodec.releaseOutputBuffer(outIdx, false)
                            if ((bufferInfo.flags and MediaCodec.BUFFER_FLAG_END_OF_STREAM) != 0) {
                                eosReceived = true
                                break
                            }
                        }
                    }
                }

                while (!eosReceived) {
                    if (!eosSent) {
                        val inIdx = activeCodec.dequeueInputBuffer(10_000)
                        if (inIdx >= 0) {
                            val inBuf = activeCodec.getInputBuffer(inIdx)
                            if (inBuf != null) {
                                inBuf.clear()
                                if (bytesRemaining <= 0L) {
                                    val eosPts = (totalMonoSamplesFed * 1_000_000L) / meta.sampleRate
                                    activeCodec.queueInputBuffer(inIdx, 0, 0, eosPts, MediaCodec.BUFFER_FLAG_END_OF_STREAM)
                                    eosSent = true
                                } else {
                                    val maxMonoBytes = inBuf.capacity() and -2
                                    val maxReadBytes = if (meta.numChannels == 2) maxMonoBytes * 2 else maxMonoBytes
                                    val toRead = minOf(maxReadBytes.toLong(), bytesRemaining).toInt()
                                    val alignedToRead = toRead - (toRead % meta.blockAlign.coerceAtLeast(2))
                                    if (alignedToRead <= 0) {
                                        bytesRemaining = 0L
                                        val eosPts = (totalMonoSamplesFed * 1_000_000L) / meta.sampleRate
                                        activeCodec.queueInputBuffer(inIdx, 0, 0, eosPts, MediaCodec.BUFFER_FLAG_END_OF_STREAM)
                                        eosSent = true
                                    } else {
                                        val raw = ByteArray(alignedToRead)
                                        val actualRead = readFullyFromStream(bis, raw, alignedToRead)
                                        if (actualRead <= 0) {
                                            bytesRemaining = 0L
                                            val eosPts = (totalMonoSamplesFed * 1_000_000L) / meta.sampleRate
                                            activeCodec.queueInputBuffer(inIdx, 0, 0, eosPts, MediaCodec.BUFFER_FLAG_END_OF_STREAM)
                                            eosSent = true
                                        } else {
                                            bytesRemaining -= actualRead
                                            val monoBytes: ByteArray
                                            if (meta.numChannels == 2) {
                                                val samplePairs = actualRead / 4
                                                monoBytes = ByteArray(samplePairs * 2)
                                                val inBb = ByteBuffer.wrap(raw).order(ByteOrder.LITTLE_ENDIAN)
                                                val outBb = ByteBuffer.wrap(monoBytes).order(ByteOrder.LITTLE_ENDIAN)
                                                for (s in 0 until samplePairs) {
                                                    val left = inBb.short.toInt()
                                                    val right = inBb.short.toInt()
                                                    outBb.putShort(((left + right) / 2).toShort())
                                                }
                                            } else {
                                                monoBytes = if (actualRead == raw.size) raw else raw.copyOf(actualRead)
                                            }
                                            agcLimiter.processMonoPcm16(monoBytes, monoBytes.size)
                                            val ptsUs = (totalMonoSamplesFed * 1_000_000L) / meta.sampleRate
                                            totalMonoSamplesFed += (monoBytes.size / 2L)
                                            inBuf.put(monoBytes)
                                            activeCodec.queueInputBuffer(inIdx, 0, monoBytes.size, ptsUs, 0)
                                        }
                                    }
                                }
                            }
                        }
                    }
                    drainOutput(if (eosSent) 10_000 else 0)
                }
            }

            if (muxerStarted) {
                muxer?.stop()
                muxerStarted = false
            }
            muxer?.release()
            muxer = null
            codec?.stop()
            codec?.release()
            codec = null

            if (!outFile.exists() || outFile.length() <= 1024L) {
                outFile.delete()
                return null
            }

            // Validasi ketat durasi M4A hasil kompresi harus sesuai dengan WAV asli
            val wavDur = extractAudioDurationSeconds(wavPath)
            val m4aDur = extractAudioDurationSeconds(outFile.absolutePath)
            if (m4aDur <= 0 || (wavDur > 0 && kotlin.math.abs(wavDur - m4aDur) > 5)) {
                outFile.delete()
                return null
            }

            return outFile.absolutePath
        } catch (_: Exception) {
            try { outFile.delete() } catch (_: Exception) {}
            return null
        } finally {
            try { if (muxerStarted) muxer?.stop() } catch (_: Exception) {}
            try { muxer?.release() } catch (_: Exception) {}
            try { codec?.stop() } catch (_: Exception) {}
            try { codec?.release() } catch (_: Exception) {}
        }
    }

    /**
     * Cek cepat level suara file M4A; hanya jika terdeteksi pelan, jalankan Soft AGC + Limiter
     * lalu re-encode ke M4A baru (jika sudah normal, langsung lewati tanpa re-encode).
     */
    private fun enhanceM4aIfQuiet(srcPath: String, outPath: String): String? {
        val srcFile = File(srcPath)
        val outFile = File(outPath)
        val extractor = MediaExtractor()
        var decoder: MediaCodec? = null
        var encoder: MediaCodec? = null
        var muxer: MediaMuxer? = null
        var muxerStarted = false
        var stage2Extractor: MediaExtractor? = null

        try {
            extractor.setDataSource(srcFile.absolutePath)
            var audioTrack = -1
            var inFormat: MediaFormat? = null
            for (i in 0 until extractor.trackCount) {
                val fmt = extractor.getTrackFormat(i)
                val mime = fmt.getString(MediaFormat.KEY_MIME) ?: ""
                if (mime.startsWith("audio/")) {
                    audioTrack = i
                    inFormat = fmt
                    break
                }
            }
            if (audioTrack < 0 || inFormat == null) return null

            val inMime = inFormat.getString(MediaFormat.KEY_MIME) ?: return null
            val durationUs = if (inFormat.containsKey(MediaFormat.KEY_DURATION)) {
                inFormat.getLong(MediaFormat.KEY_DURATION)
            } else {
                extractAudioDurationSeconds(srcPath) * 1_000_000L
            }

            extractor.selectTrack(audioTrack)
            val activeDecoder = MediaCodec.createDecoderByType(inMime)
            decoder = activeDecoder
            activeDecoder.configure(inFormat, null, null, 0)
            activeDecoder.start()

            // Tahap 1: Probe cepat maksimal 5 titik sampel (masing-masing 1,5 detik)
            val probeInfo = MediaCodec.BufferInfo()
            val samplePoints = if (durationUs > 10_000_000L) {
                listOf(0L, durationUs / 5, (durationUs * 2) / 5, (durationUs * 3) / 5, (durationUs * 4) / 5)
            } else {
                listOf(0L)
            }

            var speechSumSq = 0.0
            var speechSamples = 0L
            var maxPeak = 0.0
            var decodedChannels = inFormat.getInteger(MediaFormat.KEY_CHANNEL_COUNT)
            var decodedSampleRate = inFormat.getInteger(MediaFormat.KEY_SAMPLE_RATE)

            for (seekUs in samplePoints) {
                extractor.seekTo(seekUs, MediaExtractor.SEEK_TO_CLOSEST_SYNC)
                activeDecoder.flush()
                var windowSamples = 0L
                val maxWindowSamples = decodedSampleRate.toLong() * 2L
                var doneWindow = false
                var inputDone = false

                while (!doneWindow) {
                    if (!inputDone) {
                        val inIdx = activeDecoder.dequeueInputBuffer(5_000)
                        if (inIdx >= 0) {
                            val buf = activeDecoder.getInputBuffer(inIdx)
                            if (buf != null) {
                                val size = extractor.readSampleData(buf, 0)
                                if (size < 0) {
                                    activeDecoder.queueInputBuffer(inIdx, 0, 0, 0L, MediaCodec.BUFFER_FLAG_END_OF_STREAM)
                                    inputDone = true
                                } else {
                                    activeDecoder.queueInputBuffer(inIdx, 0, size, extractor.sampleTime, 0)
                                    extractor.advance()
                                }
                            }
                        }
                    }

                    val outIdx = activeDecoder.dequeueOutputBuffer(probeInfo, 5_000)
                    if (outIdx == MediaCodec.INFO_OUTPUT_FORMAT_CHANGED) {
                        val outFmt = activeDecoder.outputFormat
                        if (outFmt.containsKey(MediaFormat.KEY_CHANNEL_COUNT)) {
                            decodedChannels = outFmt.getInteger(MediaFormat.KEY_CHANNEL_COUNT)
                        }
                        if (outFmt.containsKey(MediaFormat.KEY_SAMPLE_RATE)) {
                            decodedSampleRate = outFmt.getInteger(MediaFormat.KEY_SAMPLE_RATE)
                        }
                    } else if (outIdx >= 0) {
                        val outBuf = activeDecoder.getOutputBuffer(outIdx)
                        if (outBuf != null && probeInfo.size > 0) {
                            outBuf.position(probeInfo.offset)
                            outBuf.limit(probeInfo.offset + probeInfo.size)
                            val pcm = ByteArray(probeInfo.size)
                            outBuf.get(pcm)
                            val bb = ByteBuffer.wrap(pcm).order(ByteOrder.LITTLE_ENDIAN)
                            val n = pcm.size / 2
                            var frameSq = 0.0
                            for (i in 0 until n) {
                                val v = kotlin.math.abs(bb.getShort(i * 2) / 32768.0)
                                if (v > maxPeak) maxPeak = v
                                frameSq += v * v
                            }
                            if (n > 0) {
                                val frameRms = kotlin.math.sqrt(frameSq / n)
                                if (frameRms > 0.004) {
                                    speechSumSq += frameSq
                                    speechSamples += n
                                }
                                windowSamples += n / decodedChannels.coerceAtLeast(1)
                            }
                        }
                        activeDecoder.releaseOutputBuffer(outIdx, false)
                        if ((probeInfo.flags and MediaCodec.BUFFER_FLAG_END_OF_STREAM) != 0 || windowSamples >= maxWindowSamples) {
                            doneWindow = true
                        }
                    } else if (inputDone && outIdx == MediaCodec.INFO_TRY_AGAIN_LATER) {
                        doneWindow = true
                    }
                }
            }

            if (speechSamples == 0L) return null // Hening total, biar Gemini deteksi is_empty_audio
            val avgSpeechRms = kotlin.math.sqrt(speechSumSq / speechSamples)
            if (avgSpeechRms >= 0.045 || maxPeak >= 0.35) {
                return null // Suara sudah cukup lantang, tidak perlu re-encode
            }

            // Tahap 2: Suara terdeteksi pelan -> Tutup decoder probe, lalu buka instance segar agar bebas bug flush OEM
            try { activeDecoder.stop() } catch (_: Exception) {}
            try { activeDecoder.release() } catch (_: Exception) {}
            decoder = null
            try { extractor.release() } catch (_: Exception) {}

            outFile.parentFile?.let { if (!it.exists()) it.mkdirs() }
            if (outFile.exists()) outFile.delete()

            val freshExtractor = MediaExtractor()
            stage2Extractor = freshExtractor
            freshExtractor.setDataSource(srcFile.absolutePath)
            var freshTrack = -1
            var freshInFormat: MediaFormat? = null
            for (i in 0 until freshExtractor.trackCount) {
                val fmt = freshExtractor.getTrackFormat(i)
                val mime = fmt.getString(MediaFormat.KEY_MIME) ?: ""
                if (mime.startsWith("audio/")) {
                    freshTrack = i
                    freshInFormat = fmt
                    break
                }
            }
            if (freshTrack < 0 || freshInFormat == null) {
                try { freshExtractor.release() } catch (_: Exception) {}
                return null
            }
            freshExtractor.selectTrack(freshTrack)

            val freshDecoder = MediaCodec.createDecoderByType(inMime)
            decoder = freshDecoder
            freshDecoder.configure(freshInFormat, null, null, 0)
            freshDecoder.start()

            val targetRate = decodedSampleRate.coerceIn(8000, 48000)
            val targetBitRate = if (targetRate >= 44100) 48000 else 32000
            val encFormat = MediaFormat.createAudioFormat(MediaFormat.MIMETYPE_AUDIO_AAC, targetRate, 1).apply {
                setInteger(MediaFormat.KEY_AAC_PROFILE, MediaCodecInfo.CodecProfileLevel.AACObjectLC)
                setInteger(MediaFormat.KEY_BIT_RATE, targetBitRate)
                setInteger(MediaFormat.KEY_MAX_INPUT_SIZE, 32768)
            }

            val activeEncoder = MediaCodec.createEncoderByType(MediaFormat.MIMETYPE_AUDIO_AAC)
            encoder = activeEncoder
            activeEncoder.configure(encFormat, null, null, MediaCodec.CONFIGURE_FLAG_ENCODE)
            activeEncoder.start()

            val activeMuxer = MediaMuxer(outFile.absolutePath, MediaMuxer.OutputFormat.MUXER_OUTPUT_MPEG_4)
            muxer = activeMuxer
            var trackIndex = -1
            var lastPtsUs = 0L
            var totalMonoSamplesFed = 0L
            val agcLimiter = SoftAgcLimiter()

            val decInfo = MediaCodec.BufferInfo()
            val encInfo = MediaCodec.BufferInfo()
            var decInputDone = false
            var decOutputDone = false
            var encInputDone = false
            var encOutputDone = false

            fun drainEncoder(timeoutUs: Long) {
                while (true) {
                    val eOut = activeEncoder.dequeueOutputBuffer(encInfo, timeoutUs)
                    if (eOut == MediaCodec.INFO_TRY_AGAIN_LATER) {
                        break
                    } else if (eOut == MediaCodec.INFO_OUTPUT_FORMAT_CHANGED) {
                        if (!muxerStarted) {
                            trackIndex = activeMuxer.addTrack(activeEncoder.outputFormat)
                            activeMuxer.start()
                            muxerStarted = true
                        }
                    } else if (eOut >= 0) {
                        val eBuf = activeEncoder.getOutputBuffer(eOut)
                        if (eBuf != null && encInfo.size > 0 && muxerStarted && (encInfo.flags and MediaCodec.BUFFER_FLAG_CODEC_CONFIG) == 0) {
                            eBuf.position(encInfo.offset)
                            eBuf.limit(encInfo.offset + encInfo.size)
                            if (encInfo.presentationTimeUs < lastPtsUs) {
                                encInfo.presentationTimeUs = lastPtsUs
                            }
                            lastPtsUs = encInfo.presentationTimeUs
                            activeMuxer.writeSampleData(trackIndex, eBuf, encInfo)
                        }
                        activeEncoder.releaseOutputBuffer(eOut, false)
                        if ((encInfo.flags and MediaCodec.BUFFER_FLAG_END_OF_STREAM) != 0) {
                            encOutputDone = true
                            break
                        }
                    }
                }
            }

            fun feedEncoder(monoBytes: ByteArray) {
                var offset = 0
                while (offset < monoBytes.size) {
                    val eIn = activeEncoder.dequeueInputBuffer(10_000)
                    if (eIn >= 0) {
                        val eBuf = activeEncoder.getInputBuffer(eIn)
                        if (eBuf != null) {
                            eBuf.clear()
                            val chunkLen = minOf(eBuf.capacity() and -2, monoBytes.size - offset)
                            val ptsUs = (totalMonoSamplesFed * 1_000_000L) / targetRate
                            totalMonoSamplesFed += (chunkLen / 2L)
                            eBuf.put(monoBytes, offset, chunkLen)
                            activeEncoder.queueInputBuffer(eIn, 0, chunkLen, ptsUs, 0)
                            offset += chunkLen
                        }
                    }
                    drainEncoder(0)
                }
            }

            while (!encOutputDone) {
                if (!decInputDone) {
                    val dIn = freshDecoder.dequeueInputBuffer(5_000)
                    if (dIn >= 0) {
                        val dBuf = freshDecoder.getInputBuffer(dIn)
                        if (dBuf != null) {
                            val size = freshExtractor.readSampleData(dBuf, 0)
                            if (size < 0) {
                                freshDecoder.queueInputBuffer(dIn, 0, 0, 0L, MediaCodec.BUFFER_FLAG_END_OF_STREAM)
                                decInputDone = true
                            } else {
                                freshDecoder.queueInputBuffer(dIn, 0, size, freshExtractor.sampleTime, 0)
                                freshExtractor.advance()
                            }
                        }
                    }
                }

                if (!decOutputDone) {
                    val dOut = freshDecoder.dequeueOutputBuffer(decInfo, 5_000)
                    if (dOut == MediaCodec.INFO_OUTPUT_FORMAT_CHANGED) {
                        val outFmt = freshDecoder.outputFormat
                        if (outFmt.containsKey(MediaFormat.KEY_CHANNEL_COUNT)) {
                            decodedChannels = outFmt.getInteger(MediaFormat.KEY_CHANNEL_COUNT)
                        }
                    } else if (dOut >= 0) {
                        val dBuf = freshDecoder.getOutputBuffer(dOut)
                        if (dBuf != null && decInfo.size > 0) {
                            dBuf.position(decInfo.offset)
                            dBuf.limit(decInfo.offset + decInfo.size)
                            val rawPcm = ByteArray(decInfo.size)
                            dBuf.get(rawPcm)
                            val monoBytes: ByteArray = if (decodedChannels >= 2) {
                                val step = decodedChannels * 2
                                val count = rawPcm.size / step
                                val out = ByteArray(count * 2)
                                val inBb = ByteBuffer.wrap(rawPcm).order(ByteOrder.LITTLE_ENDIAN)
                                val outBb = ByteBuffer.wrap(out).order(ByteOrder.LITTLE_ENDIAN)
                                for (i in 0 until count) {
                                    var sum = 0
                                    for (c in 0 until decodedChannels) {
                                        sum += inBb.short.toInt()
                                    }
                                    outBb.putShort((sum / decodedChannels).toShort())
                                }
                                out
                            } else {
                                rawPcm
                            }
                            agcLimiter.processMonoPcm16(monoBytes, monoBytes.size)
                            feedEncoder(monoBytes)
                        }
                        freshDecoder.releaseOutputBuffer(dOut, false)
                        if ((decInfo.flags and MediaCodec.BUFFER_FLAG_END_OF_STREAM) != 0) {
                            decOutputDone = true
                        }
                    }
                } else if (!encInputDone) {
                    val eIn = activeEncoder.dequeueInputBuffer(10_000)
                    if (eIn >= 0) {
                        val eosPts = (totalMonoSamplesFed * 1_000_000L) / targetRate
                        activeEncoder.queueInputBuffer(eIn, 0, 0, eosPts, MediaCodec.BUFFER_FLAG_END_OF_STREAM)
                        encInputDone = true
                    }
                }
                drainEncoder(if (encInputDone) 10_000 else 0)
            }

            try { freshExtractor.release() } catch (_: Exception) {}

            if (muxerStarted) {
                muxer?.stop()
                muxerStarted = false
            }
            muxer?.release()
            muxer = null
            encoder?.stop()
            encoder?.release()
            encoder = null
            decoder?.stop()
            decoder?.release()
            decoder = null

            if (!outFile.exists() || outFile.length() <= 1024L || !isValidAudioContainer(outFile.absolutePath)) {
                outFile.delete()
                return null
            }

            val srcDur = extractAudioDurationSeconds(srcPath)
            val dstDur = extractAudioDurationSeconds(outFile.absolutePath)
            if (dstDur <= 0 || (srcDur > 0 && kotlin.math.abs(srcDur - dstDur) > 5)) {
                outFile.delete()
                return null
            }

            return outFile.absolutePath
        } catch (_: Exception) {
            try { outFile.delete() } catch (_: Exception) {}
            return null
        } finally {
            try { if (muxerStarted) muxer?.stop() } catch (_: Exception) {}
            try { muxer?.release() } catch (_: Exception) {}
            try { encoder?.stop() } catch (_: Exception) {}
            try { encoder?.release() } catch (_: Exception) {}
            try { decoder?.stop() } catch (_: Exception) {}
            try { decoder?.release() } catch (_: Exception) {}
            try { stage2Extractor?.release() } catch (_: Exception) {}
            try { extractor.release() } catch (_: Exception) {}
        }
    }

    private fun isValidAudioContainer(filePath: String): Boolean {
        val checkExtractor = MediaExtractor()
        return try {
            checkExtractor.setDataSource(filePath)
            var foundAudio = false
            for (i in 0 until checkExtractor.trackCount) {
                val mime = checkExtractor.getTrackFormat(i).getString(MediaFormat.KEY_MIME) ?: ""
                if (mime.startsWith("audio/")) {
                    checkExtractor.selectTrack(i)
                    foundAudio = true
                    break
                }
            }
            if (!foundAudio) return false
            val buf = ByteBuffer.allocate(64 * 1024)
            checkExtractor.readSampleData(buf, 0) > 0
        } catch (_: Exception) {
            false
        } finally {
            try { checkExtractor.release() } catch (_: Exception) {}
        }
    }

    private fun splitWavFile(sourceFile: File, segmentSeconds: Int, outDir: File): List<String> {
        val chunks = mutableListOf<String>()
        RandomAccessFile(sourceFile, "r").use { raf ->
            val meta = parseWavMetadata(raf) ?: return emptyList()
            val align = meta.blockAlign.coerceAtLeast(1)
            var bytesPerSegment = segmentSeconds.toLong() * meta.byteRate.toLong()
            bytesPerSegment = (bytesPerSegment / align) * align
            if (bytesPerSegment <= 0) return emptyList()

            if (meta.dataSize <= bytesPerSegment) return listOf(sourceFile.absolutePath)

            val buffer = ByteArray(256 * 1024)
            var writtenTotal = 0L
            var partIndex = 1
            raf.seek(meta.dataOffset)

            while (writtenTotal < meta.dataSize) {
                val partDataSize = minOf(bytesPerSegment, meta.dataSize - writtenTotal)
                val outFile = File(outDir, "part_${partIndex}.wav")
                FileOutputStream(outFile).use { fos ->
                    fos.write(buildWavHeader(partDataSize, meta.numChannels, meta.sampleRate, meta.byteRate, align, meta.bitsPerSample))
                    var partRemaining = partDataSize
                    while (partRemaining > 0) {
                        val toRead = minOf(buffer.size.toLong(), partRemaining).toInt()
                        val read = raf.read(buffer, 0, toRead)
                        if (read <= 0) break
                        fos.write(buffer, 0, read)
                        partRemaining -= read
                    }
                }
                chunks.add(outFile.absolutePath)
                writtenTotal += partDataSize
                partIndex++
            }
        }
        return chunks
    }

    private fun buildWavHeader(
        dataSize: Long,
        numChannels: Int,
        sampleRate: Int,
        byteRate: Int,
        blockAlign: Int,
        bitsPerSample: Int
    ): ByteArray {
        val bb = ByteBuffer.allocate(44).order(ByteOrder.LITTLE_ENDIAN)
        bb.put("RIFF".toByteArray(Charsets.US_ASCII))
        bb.putInt((36L + dataSize).toInt())
        bb.put("WAVE".toByteArray(Charsets.US_ASCII))
        bb.put("fmt ".toByteArray(Charsets.US_ASCII))
        bb.putInt(16)
        bb.putShort(1)
        bb.putShort(numChannels.toShort())
        bb.putInt(sampleRate)
        bb.putInt(byteRate)
        bb.putShort(blockAlign.toShort())
        bb.putShort(bitsPerSample.toShort())
        bb.put("data".toByteArray(Charsets.US_ASCII))
        bb.putInt(dataSize.toInt())
        return bb.array()
    }

    private fun splitWithMediaMuxer(sourceFile: File, segmentSeconds: Int, outDir: File, forceRemux: Boolean = false): List<String> {
        val chunks = mutableListOf<String>()
        val extractor = MediaExtractor()
        var muxer: MediaMuxer? = null
        try {
            extractor.setDataSource(sourceFile.absolutePath)
            var audioTrackIndex = -1
            var audioFormat: MediaFormat? = null
            for (i in 0 until extractor.trackCount) {
                val fmt = extractor.getTrackFormat(i)
                val mime = fmt.getString(MediaFormat.KEY_MIME) ?: ""
                if (mime.startsWith("audio/")) {
                    audioTrackIndex = i
                    audioFormat = fmt
                    break
                }
            }
            if (audioTrackIndex < 0 || audioFormat == null) return emptyList()

            val totalDurationUs = if (audioFormat.containsKey(MediaFormat.KEY_DURATION)) {
                audioFormat.getLong(MediaFormat.KEY_DURATION)
            } else {
                extractAudioDurationSeconds(sourceFile.absolutePath) * 1_000_000L
            }
            val segmentUs = segmentSeconds.toLong() * 1_000_000L
            if (!forceRemux && totalDurationUs in 1L..segmentUs) return listOf(sourceFile.absolutePath)

            extractor.selectTrack(audioTrackIndex)
            val maxInputSize = if (audioFormat.containsKey(MediaFormat.KEY_MAX_INPUT_SIZE)) {
                audioFormat.getInteger(MediaFormat.KEY_MAX_INPUT_SIZE).coerceAtLeast(256 * 1024)
            } else {
                512 * 1024
            }
            val buffer = ByteBuffer.allocate(maxInputSize)
            val bufferInfo = MediaCodec.BufferInfo()

            var partIndex = 1
            var currentFile = File(outDir, "part_${partIndex}.m4a")
            var activeMuxer = MediaMuxer(currentFile.absolutePath, MediaMuxer.OutputFormat.MUXER_OUTPUT_MPEG_4)
            muxer = activeMuxer
            var muxerTrack = activeMuxer.addTrack(audioFormat)
            activeMuxer.start()
            var chunkStartUs = 0L
            var hasSamplesInChunk = false
            var sampleIndex = 0

            while (true) {
                buffer.clear()
                val sampleSize = extractor.readSampleData(buffer, 0)
                if (sampleSize < 0) break

                val currentIdx = sampleIndex++
                // Xiaomi MPEG4Writer menaruh CSD-0 (2 byte 0x14 0x08) sebagai sample ke-0 di mdat;
                // lewati agar kontainer M4A hasil remux bersih tanpa sample korup.
                if (currentIdx == 0 && sampleSize <= 4) {
                    extractor.advance()
                    continue
                }

                val sampleTime = extractor.sampleTime
                if (!hasSamplesInChunk) {
                    chunkStartUs = sampleTime
                } else if (sampleTime - chunkStartUs >= segmentUs) {
                    activeMuxer.stop()
                    activeMuxer.release()
                    chunks.add(currentFile.absolutePath)

                    partIndex++
                    currentFile = File(outDir, "part_${partIndex}.m4a")
                    activeMuxer = MediaMuxer(currentFile.absolutePath, MediaMuxer.OutputFormat.MUXER_OUTPUT_MPEG_4)
                    muxer = activeMuxer
                    muxerTrack = activeMuxer.addTrack(audioFormat)
                    activeMuxer.start()
                    chunkStartUs = sampleTime
                    hasSamplesInChunk = false
                }

                bufferInfo.offset = 0
                bufferInfo.size = sampleSize
                bufferInfo.presentationTimeUs = (sampleTime - chunkStartUs).coerceAtLeast(0L)
                bufferInfo.flags = extractor.sampleFlags
                activeMuxer.writeSampleData(muxerTrack, buffer, bufferInfo)
                hasSamplesInChunk = true
                extractor.advance()
            }

            if (hasSamplesInChunk) {
                activeMuxer.stop()
                activeMuxer.release()
                chunks.add(currentFile.absolutePath)
            } else {
                try { activeMuxer.release() } catch (_: Exception) {}
                if (currentFile.exists()) currentFile.delete()
            }
            muxer = null
            return chunks
        } catch (_: Exception) {
            try { muxer?.release() } catch (_: Exception) {}
            chunks.forEach { File(it).delete() }
            return emptyList()
        } finally {
            try { extractor.release() } catch (_: Exception) {}
        }
    }

    private fun splitByFileSizeProportional(
        sourceFile: File,
        durationSec: Int,
        segmentSeconds: Int,
        outDir: File,
        ext: String
    ): List<String> {
        val totalLen = sourceFile.length()
        if (totalLen <= 0L || durationSec <= segmentSeconds) return listOf(sourceFile.absolutePath)

        val numChunks = ((durationSec + segmentSeconds - 1) / segmentSeconds).coerceAtLeast(1)
        if (numChunks <= 1) return listOf(sourceFile.absolutePath)

        val bytesPerChunk = (totalLen / numChunks).coerceAtLeast(1024L * 1024L)
        val chunks = mutableListOf<String>()
        val buffer = ByteArray(256 * 1024)

        FileInputStream(sourceFile).use { fis ->
            var remainingTotal = totalLen
            var partIndex = 1
            while (remainingTotal > 0) {
                val targetBytes = if (partIndex == numChunks) remainingTotal else minOf(bytesPerChunk, remainingTotal)
                val outFile = File(outDir, "part_${partIndex}$ext")
                FileOutputStream(outFile).use { fos ->
                    var left = targetBytes
                    while (left > 0) {
                        val toRead = minOf(buffer.size.toLong(), left).toInt()
                        val read = fis.read(buffer, 0, toRead)
                        if (read <= 0) break
                        fos.write(buffer, 0, read)
                        left -= read
                        remainingTotal -= read
                    }
                }
                if (outFile.length() > 0) {
                    chunks.add(outFile.absolutePath)
                }
                partIndex++
            }
        }
        return chunks
    }
}
