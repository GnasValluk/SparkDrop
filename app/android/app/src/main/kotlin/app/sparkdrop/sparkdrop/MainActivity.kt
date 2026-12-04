package app.sparkdrop.sparkdrop

import android.Manifest
import android.app.AlarmManager
import android.app.NotificationManager
import android.app.PendingIntent
import android.content.ActivityNotFoundException
import android.content.ContentValues
import android.content.Intent
import android.content.pm.PackageManager
import android.net.Uri
import android.os.Build
import android.os.Bundle
import android.os.Environment
import android.os.Handler
import android.os.Looper
import android.os.SystemClock
import android.provider.DocumentsContract
import android.provider.MediaStore
import android.provider.OpenableColumns
import android.widget.Toast
import androidx.core.content.FileProvider
import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel
import java.io.File
import java.io.IOException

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
    private var platformChannel: MethodChannel? = null
    private var pendingPick: MethodChannel.Result? = null
    private var pendingFolders = false
    private var pendingRoute: String? = null
    private val wifiDirect by lazy { WifiDirectBridge(this) }
    private val wifiDirectPermissionRequest = 4102

    override fun onCreate(savedInstanceState: Bundle?) {
        super.onCreate(savedInstanceState)
        pendingRoute = intent?.getStringExtra("route")
        TransferService.ensureChannels(this)
    }

    override fun onNewIntent(intent: Intent) {
        super.onNewIntent(intent)
        setIntent(intent)
        val route = intent.getStringExtra("route") ?: return
        if (route.isEmpty()) return
        val channel = platformChannel
        if (channel == null) {
            pendingRoute = route
        } else {
            channel.invokeMethod("notificationRoute", route)
        }
    }

    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        val channel = MethodChannel(flutterEngine.dartExecutor.binaryMessenger, channelName)
        platformChannel = channel
        channel.setMethodCallHandler { call, result ->
                when (call.method) {
                    "paths" -> result.success(paths())
                    "initialNotificationRoute" -> {
                        result.success(pendingRoute)
                        pendingRoute = null
                    }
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
                    "saveToDownloads" -> {
                        val paths = call.argument<List<String>>("paths") ?: emptyList()
                        saveToDownloads(paths, result)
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
                            call.argument<String>("type") ?: "info",
                            call.argument<String>("route"),
                            call.argument<String>("id"),
                        )
                        result.success(true)
                    }
                    "requestNotificationPermission" -> {
                        requestNotificationPermission()
                        result.success(true)
                    }
                    "networkLinks" -> result.success(NetworkBridge.links(this))
                    "openNetworkSettings" -> result.success(
                        NetworkBridge.openSettings(
                            this,
                            call.argument<String>("target") ?: "internet",
                        ),
                    )
                    "requestWifiDirectPermissions" ->
                        result.success(requestWifiDirectPermissions())
                    "wifiDirectStatus" -> result.success(wifiDirect.status())
                    "wifiDirectCreate" -> wifiDirect.create(result)
                    "wifiDirectDiscover" -> wifiDirect.discover(
                        call.argument<Int>("timeoutMs") ?: 8000,
                        result,
                    )
                    "wifiDirectConnect" -> {
                        val address = call.argument<String>("address")
                        if (address.isNullOrEmpty()) {
                            result.success(
                                mapOf("ok" to false, "error" to "missing address"),
                            )
                        } else {
                            wifiDirect.connect(address, result)
                        }
                    }
                    "wifiDirectRemove" -> wifiDirect.remove(result)
                    "onboardingState" -> result.success(onboardingState())
                    "setOnboardingState" -> {
                        setOnboardingState(call.argument<Int>("state") ?: 1)
                        result.success(true)
                    }
                    "resetApp" -> {
                        resetApp()
                        result.success(true)
                    }
                    "uninstallApp" -> {
                        result.success(uninstallApp())
                    }
                    "readPreference" -> result.success(
                        call.argument<String>("key")?.let {
                            onboardingPrefs().getString(it, null)
                        },
                    )
                    "writePreference" -> {
                        val key = call.argument<String>("key")
                        val value = call.argument<String>("value")
                        if (key != null && value != null) {
                            onboardingPrefs().edit().putString(key, value).apply()
                        }
                        result.success(true)
                    }
                    else -> result.notImplemented()
                }
            }
    }

    override fun onDestroy() {
        wifiDirect.stop()
        super.onDestroy()
    }

    private fun requestWifiDirectPermissions(): Boolean {
        val permission = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.TIRAMISU) {
            Manifest.permission.NEARBY_WIFI_DEVICES
        } else {
            Manifest.permission.ACCESS_FINE_LOCATION
        }
        if (checkSelfPermission(permission) == PackageManager.PERMISSION_GRANTED) {
            return true
        }
        requestPermissions(arrayOf(permission), wifiDirectPermissionRequest)
        return false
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

    private fun onboardingPrefs() =
        getSharedPreferences("sparkdrop", MODE_PRIVATE)

    private fun onboardingState(): Int =
        onboardingPrefs().getInt("onboarding", 0)

    private fun setOnboardingState(state: Int) {
        onboardingPrefs().edit().putInt("onboarding", state).apply()
    }

    /**
     * Wipe app-private storage and restart into the welcome screen.
     *
     * The Dart side stops the Rust node first, so no database handle is held.
     * The process is killed after scheduling a fresh launch, which releases
     * every native handle and Flutter isolate.
     */
    private fun resetApp() {
        TransferService.stop(this)
        (getSystemService(NOTIFICATION_SERVICE) as? NotificationManager)?.cancelAll()
        Thread {
            deleteContents(filesDir)
            deleteContents(cacheDir)
            deleteContents(noBackupFilesDir)
            deleteContents(File(applicationInfo.dataDir, "shared_prefs"))
            deleteContents(File(applicationInfo.dataDir, "databases"))
            deleteContents(File(applicationInfo.dataDir, "code_cache"))
            getExternalFilesDirs(null).filterNotNull().forEach { deleteContents(it) }
            getExternalCacheDirs().filterNotNull().forEach { deleteContents(it) }
            scheduleRestart()
            Handler(Looper.getMainLooper()).postDelayed({
                android.os.Process.killProcess(android.os.Process.myPid())
            }, 350)
        }.start()
    }

    private fun scheduleRestart() {
        val launch = packageManager.getLaunchIntentForPackage(packageName) ?: return
        launch.addFlags(Intent.FLAG_ACTIVITY_NEW_TASK or Intent.FLAG_ACTIVITY_CLEAR_TASK)
        val pending = PendingIntent.getActivity(
            this,
            RESET_REQUEST,
            launch,
            PendingIntent.FLAG_CANCEL_CURRENT or PendingIntent.FLAG_IMMUTABLE,
        )
        val alarm = getSystemService(ALARM_SERVICE) as? AlarmManager ?: return
        alarm.set(
            AlarmManager.ELAPSED_REALTIME_WAKEUP,
            SystemClock.elapsedRealtime() + 900,
            pending,
        )
    }

    private fun deleteContents(dir: File) {
        if (!dir.exists()) return
        dir.listFiles()?.forEach { child -> child.deleteRecursively() }
    }

    private fun uninstallApp(): Boolean {
        TransferService.stop(this)
        return try {
            startActivity(
                Intent(Intent.ACTION_DELETE, Uri.parse("package:$packageName"))
                    .addFlags(Intent.FLAG_ACTIVITY_NEW_TASK),
            )
            true
        } catch (error: ActivityNotFoundException) {
            Toast.makeText(this, error.message, Toast.LENGTH_SHORT).show()
            false
        }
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

    /**
     * Copy received files or folders into the public Downloads/SparkDrop tree.
     *
     * API 29+ goes through MediaStore so no storage permission is needed; older
     * releases write the public Downloads directory directly and rely on the
     * `maxSdkVersion="28"` storage permission. Returns the destination paths
     * that were written, relative to the public storage root where possible.
     */
    private fun saveToDownloads(paths: List<String>, result: MethodChannel.Result) {
        if (paths.isEmpty()) {
            result.success(emptyList<String>())
            return
        }
        Thread {
            try {
                val saved = paths.flatMap { saveToPublicDownloads(File(it), "") }
                runOnUiThread { result.success(saved) }
            } catch (error: Exception) {
                runOnUiThread { result.error("save", error.message, null) }
            }
        }.start()
    }

    private fun saveToPublicDownloads(source: File, relativeDir: String): List<String> {
        if (!source.exists()) return emptyList()
        if (source.isDirectory) {
            val name = source.name.takeIf { it.isNotBlank() } ?: "SparkDrop"
            val childDir = if (relativeDir.isEmpty()) name else "$relativeDir/$name"
            val saved = mutableListOf<String>()
            source.listFiles()?.sortedBy { it.name }?.forEach { child ->
                saved.addAll(saveToPublicDownloads(child, childDir))
            }
            return saved
        }
        val dir = relativeDir.ifEmpty { "SparkDrop" }
        val written = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.Q) {
            copyToMediaStore(source, dir)
        } else {
            copyToLegacyDownloads(source, dir)
        }
        return listOfNotNull(written)
    }

    private fun copyToMediaStore(source: File, relativeDir: String): String? {
        val name = source.name
        val relative = "${Environment.DIRECTORY_DOWNLOADS}/$relativeDir"
        val values = ContentValues().apply {
            put(MediaStore.MediaColumns.DISPLAY_NAME, name)
            put(MediaStore.MediaColumns.MIME_TYPE, mimeFor(source))
            put(MediaStore.MediaColumns.RELATIVE_PATH, relative)
            put(MediaStore.MediaColumns.IS_PENDING, 1)
        }
        val uri = contentResolver.insert(MediaStore.Downloads.EXTERNAL_CONTENT_URI, values)
            ?: throw IOException("MediaStore rejected $name")
        try {
            contentResolver.openOutputStream(uri)?.use { output ->
                source.inputStream().use { input -> input.copyTo(output) }
            } ?: throw IOException("cannot write $uri")
            contentResolver.update(
                uri,
                ContentValues().apply { put(MediaStore.MediaColumns.IS_PENDING, 0) },
                null,
                null,
            )
        } catch (error: Exception) {
            contentResolver.delete(uri, null, null)
            throw error
        }
        return "$relative/$name"
    }

    private fun copyToLegacyDownloads(source: File, relativeDir: String): String? {
        val root = Environment.getExternalStoragePublicDirectory(
            Environment.DIRECTORY_DOWNLOADS,
        )
        val targetDir = File(root, relativeDir).apply { mkdirs() }
        if (!targetDir.isDirectory) return null
        val target = uniqueTarget(targetDir, source.name)
        source.inputStream().use { input ->
            target.outputStream().use { output -> input.copyTo(output) }
        }
        return target.path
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
        const val RESET_REQUEST = 0x5D03
    }
}
