package app.sparkdrop.sparkdrop

import android.Manifest
import android.content.ActivityNotFoundException
import android.content.Intent
import android.content.pm.PackageManager
import android.net.Uri
import android.os.Build
import android.os.Bundle
import android.os.Environment
import android.provider.DocumentsContract
import android.provider.OpenableColumns
import android.widget.Toast
import androidx.core.content.FileProvider
import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel
import java.io.File

/**
 * Android shell for the SparkDrop node.
 *
 * The Flutter side owns the UI and the Rust node owns transfers. This activity
 * only supplies what Dart cannot reach by itself: app private paths, the
 * multicast lock used for discovery, the foreground service that keeps the
 * process alive while the screen is off, and SAF access to files.
 */
class MainActivity : FlutterActivity() {
    private val channelName = "sparkdrop/platform"
    private var pendingPick: MethodChannel.Result? = null
    private var pendingFolders = false

    override fun onCreate(savedInstanceState: Bundle?) {
        super.onCreate(savedInstanceState)
        TransferService.ensureChannel(this)
    }

    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, channelName)
            .setMethodCallHandler { call, result ->
                when (call.method) {
                    "paths" -> result.success(paths())
                    "acquireMulticast" -> {
                        MulticastLockHolder.acquire(this)
                        result.success(true)
                    }
                    "releaseMulticast" -> {
                        MulticastLockHolder.release()
                        result.success(true)
                    }
                    "pickFiles" -> {
                        val folders = call.argument<Boolean>("folders") ?: false
                        val multiple = call.argument<Boolean>("multiple") ?: true
                        pickFiles(folders, multiple, result)
                    }
                    "openPath" -> {
                        val path = call.argument<String>("path")
                        if (path.isNullOrEmpty()) {
                            result.success(false)
                        } else {
                            result.success(openPath(path))
                        }
                    }
                    "startForeground" -> {
                        TransferService.start(
                            this,
                            call.argument<String>("title") ?: "SparkDrop",
                            call.argument<String>("text") ?: "",
                        )
                        result.success(true)
                    }
                    "updateForeground" -> {
                        TransferService.update(
                            this,
                            call.argument<String>("title") ?: "SparkDrop",
                            call.argument<String>("text") ?: "",
                        )
                        result.success(true)
                    }
                    "stopForeground" -> {
                        TransferService.stop(this)
                        result.success(true)
                    }
                    "notify" -> {
                        TransferService.notify(
                            this,
                            call.argument<String>("title") ?: "SparkDrop",
                            call.argument<String>("body") ?: "",
                        )
                        result.success(true)
                    }
                    "requestNotificationPermission" -> {
                        requestNotificationPermission()
                        result.success(true)
                    }
                    else -> result.notImplemented()
                }
            }
    }

    private fun paths(): Map<String, String> {
        val data = filesDir.absolutePath
        val cache = cacheDir.absolutePath
        val downloads = getExternalFilesDir(Environment.DIRECTORY_DOWNLOADS)
            ?: File(filesDir, "received")
        val receive = File(downloads, "SparkDrop").apply { mkdirs() }
        return mapOf(
            "dataDir" to data,
            "cacheDir" to cache,
            "receiveDir" to receive.absolutePath,
            "downloadsDir" to downloads.absolutePath,
            "deviceName" to (Build.MODEL?.takeIf { it.isNotBlank() } ?: "Android"),
        )
    }

    private fun requestNotificationPermission() {
        if (Build.VERSION.SDK_INT < Build.VERSION_CODES.TIRAMISU) return
        if (checkSelfPermission(Manifest.permission.POST_NOTIFICATIONS) ==
            PackageManager.PERMISSION_GRANTED
        ) {
            return
        }
        requestPermissions(arrayOf(Manifest.permission.POST_NOTIFICATIONS), 0x5D02)
    }

    private fun pickFiles(folders: Boolean, multiple: Boolean, result: MethodChannel.Result) {
        if (pendingPick != null) {
            result.error("busy", "a picker is already open", null)
            return
        }
        pendingPick = result
        pendingFolders = folders
        val intent = if (folders) {
            Intent(Intent.ACTION_OPEN_DOCUMENT_TREE).apply {
                addFlags(Intent.FLAG_GRANT_READ_URI_PERMISSION)
            }
        } else {
            Intent(Intent.ACTION_OPEN_DOCUMENT).apply {
                addCategory(Intent.CATEGORY_OPENABLE)
                type = "*/*"
                putExtra(Intent.EXTRA_ALLOW_MULTIPLE, multiple)
                addFlags(Intent.FLAG_GRANT_READ_URI_PERMISSION)
            }
        }
        try {
            startActivityForResult(intent, REQUEST_PICK)
        } catch (error: ActivityNotFoundException) {
            pendingPick = null
            result.error("unavailable", error.message, null)
        }
    }

    @Deprecated("Deprecated in Android but still the path Flutter uses")
    override fun onActivityResult(requestCode: Int, resultCode: Int, data: Intent?) {
        super.onActivityResult(requestCode, resultCode, data)
        if (requestCode != REQUEST_PICK) return
        val reply = pendingPick ?: return
        pendingPick = null
        val tree = pendingFolders
        pendingFolders = false
        if (resultCode != RESULT_OK || data == null) {
            reply.success(emptyList<String>())
            return
        }
        val uris = mutableListOf<Uri>()
        data.clipData?.let { clip ->
            for (index in 0 until clip.itemCount) uris.add(clip.getItemAt(index).uri)
        }
        data.data?.let { uris.add(it) }
        if (uris.isEmpty()) {
            reply.success(emptyList<String>())
            return
        }
        Thread {
            val paths = try {
                if (tree) listOf(copyTree(uris.first())) else uris.mapNotNull { copyFile(it) }
            } catch (error: Exception) {
                runOnUiThread { reply.error("copy", error.message, null) }
                return@Thread
            }
            runOnUiThread { reply.success(paths) }
        }.start()
    }

    private fun copyFile(uri: Uri): String? {
        val name = displayName(uri) ?: "file-${System.currentTimeMillis()}"
        val target = uniqueTarget(pickedDir(), name)
        contentResolver.openInputStream(uri)?.use { input ->
            target.outputStream().use { output -> input.copyTo(output) }
        } ?: return null
        return target.absolutePath
    }

    private fun copyTree(root: Uri): String {
        val name = displayName(root) ?: "folder-${System.currentTimeMillis()}"
        val target = uniqueTarget(pickedDir(), name)
        target.mkdirs()
        copyChildren(root, target)
        return target.absolutePath
    }

    private fun copyChildren(treeUri: Uri, target: File) {
        val children = DocumentsContract.buildChildDocumentsUriUsingTree(
            treeUri,
            DocumentsContract.getTreeDocumentId(treeUri),
        )
        val projection = arrayOf(
            DocumentsContract.Document.COLUMN_DOCUMENT_ID,
            DocumentsContract.Document.COLUMN_DISPLAY_NAME,
            DocumentsContract.Document.COLUMN_MIME_TYPE,
        )
        contentResolver.query(children, projection, null, null, null)?.use { cursor ->
            while (cursor.moveToNext()) {
                val id = cursor.getString(0)
                val name = cursor.getString(1) ?: "item"
                val mime = cursor.getString(2)
                val doc = DocumentsContract.buildDocumentUriUsingTree(treeUri, id)
                if (mime == DocumentsContract.Document.MIME_TYPE_DIR) {
                    val child = uniqueTarget(target, name).apply { mkdirs() }
                    copyChildren(doc, child)
                } else {
                    val file = uniqueTarget(target, name)
                    contentResolver.openInputStream(doc)?.use { input ->
                        file.outputStream().use { output -> input.copyTo(output) }
                    }
                }
            }
        }
    }

    private fun pickedDir(): File = File(cacheDir, "picked").apply { mkdirs() }

    private fun uniqueTarget(parent: File, name: String): File {
        val safe = name.replace(Regex("[/\\\\:*?\"<>|]"), "_").ifBlank { "item" }
        var candidate = File(parent, safe)
        var index = 1
        val dot = safe.lastIndexOf('.')
        val base = if (dot > 0) safe.substring(0, dot) else safe
        val ext = if (dot > 0) safe.substring(dot) else ""
        while (candidate.exists()) {
            candidate = File(parent, "$base ($index)$ext")
            index += 1
        }
        return candidate
    }

    private fun displayName(uri: Uri): String? {
        if (uri.scheme == "file") return uri.lastPathSegment
        contentResolver.query(uri, arrayOf(OpenableColumns.DISPLAY_NAME), null, null, null)
            ?.use { cursor ->
                if (cursor.moveToFirst()) return cursor.getString(0)
            }
        return uri.lastPathSegment
    }

    private fun openPath(path: String): Boolean {
        val file = File(path)
        if (!file.exists()) return false
        val authority = "$packageName.fileprovider"
        val uri = FileProvider.getUriForFile(this, authority, file)
        val mime = contentResolver.getType(uri) ?: mimeFor(file)
        val intent = if (file.isDirectory) {
            Intent(Intent.ACTION_VIEW).apply {
                setDataAndType(uri, DocumentsContract.Document.MIME_TYPE_DIR)
            }
        } else {
            Intent(Intent.ACTION_VIEW).apply { setDataAndType(uri, mime) }
        }
        intent.addFlags(Intent.FLAG_GRANT_READ_URI_PERMISSION or Intent.FLAG_ACTIVITY_NEW_TASK)
        return try {
            startActivity(intent)
            true
        } catch (error: ActivityNotFoundException) {
            Toast.makeText(this, "No app can open this file", Toast.LENGTH_SHORT).show()
            false
        }
    }

    private fun mimeFor(file: File): String = when (file.extension.lowercase()) {
        "txt", "log", "md" -> "text/plain"
        "png" -> "image/png"
        "jpg", "jpeg" -> "image/jpeg"
        "gif" -> "image/gif"
        "pdf" -> "application/pdf"
        "zip" -> "application/zip"
        "mp4" -> "video/mp4"
        "mp3" -> "audio/mpeg"
        else -> "application/octet-stream"
    }

    private companion object {
        const val REQUEST_PICK = 0x5D01
    }
}
