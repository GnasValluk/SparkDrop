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
import android.webkit.MimeTypeMap
import android.widget.Toast
import androidx.core.content.FileProvider
import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel
import java.io.File
import java.io.IOException
import java.util.Locale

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
    private var pendingReceiveFolder: MethodChannel.Result? = null
    private var pendingPublish: PendingPublish? = null
    private var transientReceiveTree: Uri? = null
    private var pendingRoute: String? = null
    private val wifiDirect by lazy { WifiDirectBridge(this) }
    private val wifiDirectPermissionRequest = 4102

    private data class PendingPublish(
        val paths: List<String>,
        val useTree: Boolean,
        val result: MethodChannel.Result,
    )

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
                    "isScreenRound" -> result.success(
                        resources.configuration.isScreenRound,
                    )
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
                    "pickReceiveFolder" -> pickReceiveFolder(result)
                    "publishReceived" -> {
                        val paths = call.argument<List<String>>("paths") ?: emptyList()
                        publishReceived(paths, result)
                    }
                    "receiveFolderName" -> result.success(receiveFolderName())
                    "clearReceiveFolder" -> {
                        clearReceiveFolder()
                        result.success(receiveFolderName())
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
        // Rust writes into app-private external storage so it works without a
        // runtime permission on every API level. Completed receives are then
        // published to the folder the user chose (public Download/SparkDrop by
        // default), where every file manager can see them.
        val staging = getExternalFilesDir(Environment.DIRECTORY_DOWNLOADS)
            ?: File(filesDir, "received")
        val receive = File(staging, "SparkDrop").apply { mkdirs() }
        val publicDownloads = publicDownloadsRoot()
        return mapOf(
            "dataDir" to data,
            "cacheDir" to cache,
            "receiveDir" to receive.absolutePath,
            "downloadsDir" to publicDownloads.absolutePath,
            "deviceName" to (Build.MODEL?.takeIf { it.isNotBlank() } ?: "Android"),
        )
    }

    private fun publicDownloadsRoot(): File {
        val root = Environment.getExternalStoragePublicDirectory(
            Environment.DIRECTORY_DOWNLOADS,
        )
        return File(root, "SparkDrop")
    }

    private fun receiveFolderName(): String {
        val prefs = onboardingPrefs()
        val savedTree = prefs.getString("receive_tree", null)
        if (savedTree != null && storedReceiveTree() == null) {
            return "Download/SparkDrop"
        }
        return prefs.getString("receive_folder_name", null)
            ?.takeIf { it.isNotBlank() }
            ?: "Download/SparkDrop"
    }

    private fun savedReceiveTreeUri(): Uri? {
        val text = onboardingPrefs().getString("receive_tree", null) ?: return null
        return runCatching { Uri.parse(text) }.getOrNull()
    }

    /**
     * The chosen SAF tree, either through a persisted grant or through the
     * temporary grant from the current picker result. Some Android 7+ vendor
     * providers reject persistable grants; keeping the transient URI lets the
     * currently running app still publish into the folder the user picked.
     */
    private fun storedReceiveTree(): Uri? {
        val uri = savedReceiveTreeUri() ?: return null
        val persisted = contentResolver.persistedUriPermissions.any {
            it.uri == uri && it.isWritePermission
        }
        if (persisted) return uri
        return uri.takeIf { it == transientReceiveTree }
    }

    /**
     * Takes a persistable write grant. Some Android 7 pickers report only a
     * partial `data.flags`, so retry with both read and write before falling
     * back to the session-only grant.
     */
    private fun persistTreePermission(uri: Uri, grantedFlags: Int): Boolean {
        val fullFlags = Intent.FLAG_GRANT_READ_URI_PERMISSION or
            Intent.FLAG_GRANT_WRITE_URI_PERMISSION
        val candidates = if (grantedFlags == 0 || grantedFlags == fullFlags) {
            listOf(fullFlags)
        } else {
            listOf(grantedFlags, fullFlags)
        }
        for (flags in candidates) {
            try {
                contentResolver.takePersistableUriPermission(uri, flags)
                val persisted = contentResolver.persistedUriPermissions.any {
                    it.uri == uri && it.isWritePermission
                }
                if (persisted) return true
            } catch (_: Exception) {
                // Try the next flag combination.
            }
        }
        return false
    }

    private fun clearReceiveFolder() {
        savedReceiveTreeUri()?.let { uri ->
            contentResolver.persistedUriPermissions
                .firstOrNull { it.uri == uri }
                ?.let { permission ->
                    val flags = (if (permission.isReadPermission) {
                        Intent.FLAG_GRANT_READ_URI_PERMISSION
                    } else {
                        0
                    }) or (if (permission.isWritePermission) {
                        Intent.FLAG_GRANT_WRITE_URI_PERMISSION
                    } else {
                        0
                    })
                    if (flags != 0) {
                        runCatching {
                            contentResolver.releasePersistableUriPermission(uri, flags)
                        }
                    }
                }
        }
        transientReceiveTree = null
        onboardingPrefs().edit()
            .remove("receive_tree")
            .remove("receive_folder_name")
            .apply()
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
        requestPermissions(arrayOf(Manifest.permission.POST_NOTIFICATIONS), REQUEST_NOTIFICATIONS)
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

    private fun pickReceiveFolder(result: MethodChannel.Result) {
        if (pendingReceiveFolder != null) {
            result.error("busy", "a folder picker is already open", null)
            return
        }
        pendingReceiveFolder = result
        val intent = Intent(Intent.ACTION_OPEN_DOCUMENT_TREE).apply {
            addFlags(
                Intent.FLAG_GRANT_READ_URI_PERMISSION or
                    Intent.FLAG_GRANT_WRITE_URI_PERMISSION or
                    Intent.FLAG_GRANT_PERSISTABLE_URI_PERMISSION,
            )
        }
        try {
            startActivityForResult(intent, REQUEST_RECEIVE_FOLDER)
        } catch (error: Exception) {
            pendingReceiveFolder = null
            // Wear OS and a few vendor builds ship without DocumentsUI or
            // reject the tree intent outright. The caller shows the fallback
            // message and keeps using the default public Downloads folder.
            result.error("unavailable", error.message ?: "no folder picker", null)
        }
    }

    @Deprecated("Deprecated in Android but still the path Flutter uses")
    override fun onActivityResult(requestCode: Int, resultCode: Int, data: Intent?) {
        super.onActivityResult(requestCode, resultCode, data)
        if (requestCode == REQUEST_RECEIVE_FOLDER) {
            val reply = pendingReceiveFolder ?: return
            pendingReceiveFolder = null
            val uri = data?.data
            if (resultCode != RESULT_OK || uri == null) {
                reply.success(null)
                return
            }
            val flags = data.flags and (
                Intent.FLAG_GRANT_READ_URI_PERMISSION or
                    Intent.FLAG_GRANT_WRITE_URI_PERMISSION
                )
            val persisted = persistTreePermission(uri, flags)
            transientReceiveTree = if (persisted) null else uri
            val name = displayName(uri)?.takeIf { it.isNotBlank() }
                ?: runCatching {
                    DocumentsContract.getTreeDocumentId(uri).substringAfterLast(':')
                }.getOrNull()?.ifBlank { "SparkDrop" }
                ?: "SparkDrop"
            onboardingPrefs().edit()
                .putString("receive_tree", uri.toString())
                .putString("receive_folder_name", name)
                .apply()
            reply.success(mapOf("uri" to uri.toString(), "name" to name))
            return
        }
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
        // Tree URIs and a few vendor providers reject an OpenableColumns query
        // with IllegalArgumentException; a picked folder must never crash.
        runCatching {
            contentResolver.query(uri, arrayOf(OpenableColumns.DISPLAY_NAME), null, null, null)
                ?.use { cursor ->
                    if (cursor.moveToFirst()) return cursor.getString(0)
                }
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
        publish(paths, useTree = false, result)
    }

    /**
     * Publish a completed receive into the folder the user chose, or into
     * public Downloads/SparkDrop when no SAF tree was selected. The Rust
     * receiver keeps writing to app-private storage; this copy is what makes
     * the files visible to every file manager.
     */
    private fun publishReceived(paths: List<String>, result: MethodChannel.Result) {
        if (paths.isEmpty()) {
            result.success(emptyList<String>())
            return
        }
        publish(paths, useTree = storedReceiveTree() != null, result)
    }

    private fun publish(
        paths: List<String>,
        useTree: Boolean,
        result: MethodChannel.Result,
    ) {
        val tree = if (useTree) storedReceiveTree() else null
        // A SAF tree grant is independent from WRITE_EXTERNAL_STORAGE. Asking
        // for the legacy permission on Android 7-9 while a tree is active made
        // a denied permission drop files from the folder the user picked.
        if (tree == null && needsLegacyStoragePermission()) {
            if (pendingPublish != null) {
                result.success(emptyList<String>())
                return
            }
            pendingPublish = PendingPublish(paths, useTree, result)
            requestPermissions(
                arrayOf(Manifest.permission.WRITE_EXTERNAL_STORAGE),
                REQUEST_STORAGE,
            )
            return
        }
        Thread {
            try {
                val saved = if (tree != null) {
                    paths.flatMap { publishToTree(File(it), tree, "") }
                } else {
                    paths.flatMap { saveToPublicDownloads(File(it), "") }
                }
                runOnUiThread { result.success(saved) }
            } catch (error: Exception) {
                runOnUiThread { result.error("save", error.message, null) }
            }
        }.start()
    }

    private fun needsLegacyStoragePermission(): Boolean =
        Build.VERSION.SDK_INT <= Build.VERSION_CODES.P &&
            checkSelfPermission(Manifest.permission.WRITE_EXTERNAL_STORAGE) !=
            PackageManager.PERMISSION_GRANTED

    override fun onRequestPermissionsResult(
        requestCode: Int,
        permissions: Array<out String>,
        grantResults: IntArray,
    ) {
        super.onRequestPermissionsResult(requestCode, permissions, grantResults)
        if (requestCode != REQUEST_STORAGE) return
        val pending = pendingPublish ?: return
        pendingPublish = null
        if (grantResults.firstOrNull() == PackageManager.PERMISSION_GRANTED) {
            publish(pending.paths, pending.useTree, pending.result)
        } else {
            pending.result.success(emptyList<String>())
        }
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

    /**
     * Copy `source` into a SAF tree using DocumentProvider APIs. This never
     * materialises the destination as a filesystem path, so it works for any
     * folder the user picked through the system picker.
     */
    private fun publishToTree(source: File, treeUri: Uri, relativeDir: String): List<String> {
        if (!source.exists()) return emptyList()
        val rootId = runCatching { DocumentsContract.getTreeDocumentId(treeUri) }
            .getOrNull() ?: return emptyList()
        val root = DocumentsContract.buildDocumentUriUsingTree(treeUri, rootId)
        return copyIntoTree(source, treeUri, root, relativeDir)
    }

    private fun copyIntoTree(
        source: File,
        treeUri: Uri,
        parent: Uri,
        relativeDir: String,
    ): List<String> {
        if (source.isDirectory) {
            val dirName = uniqueDocumentName(treeUri, parent, sanitizeName(source.name, "SparkDrop"))
            val dir = createDocument(treeUri, parent, DocumentsContract.Document.MIME_TYPE_DIR, dirName)
            val next = if (relativeDir.isEmpty()) dirName else "$relativeDir/$dirName"
            val saved = mutableListOf<String>()
            source.listFiles()?.sortedBy { it.name }?.forEach { child ->
                saved.addAll(copyIntoTree(child, treeUri, dir, next))
            }
            return saved
        }
        val name = uniqueDocumentName(treeUri, parent, sanitizeName(source.name, "file"))
        val doc = createDocument(treeUri, parent, mimeFor(source), name)
        val output = contentResolver.openOutputStream(doc)
            ?: throw IOException("cannot write $name in the selected folder")
        output.use { stream ->
            source.inputStream().use { input -> input.copyTo(stream) }
        }
        return listOf(if (relativeDir.isEmpty()) name else "$relativeDir/$name")
    }

    /**
     * Create a document and normalize the returned URI back to the tree form.
     * Providers often return a plain `/document/<id>` URI, which loses the tree
     * grant when it becomes the parent of a nested directory on older Android.
     */
    private fun createDocument(treeUri: Uri, parent: Uri, mime: String, name: String): Uri {
        val created = DocumentsContract.createDocument(contentResolver, parent, mime, name)
            ?: throw IOException("cannot create $name in the selected folder")
        val id = runCatching { DocumentsContract.getDocumentId(created) }.getOrNull()
            ?: return created
        return DocumentsContract.buildDocumentUriUsingTree(treeUri, id)
    }

    private fun uniqueDocumentName(treeUri: Uri, parent: Uri, wanted: String): String {
        val existing = documentNames(treeUri, parent)
        if (wanted !in existing) return wanted
        val dot = wanted.lastIndexOf('.')
        val base = if (dot > 0) wanted.substring(0, dot) else wanted
        val ext = if (dot > 0) wanted.substring(dot) else ""
        var index = 1
        while ("$base ($index)$ext" in existing) index += 1
        return "$base ($index)$ext"
    }

    private fun documentNames(treeUri: Uri, parent: Uri): Set<String> {
        val parentId = runCatching { DocumentsContract.getDocumentId(parent) }.getOrNull()
            ?: return emptySet()
        val children = DocumentsContract.buildChildDocumentsUriUsingTree(treeUri, parentId)
        val names = mutableSetOf<String>()
        try {
            contentResolver.query(
                children,
                arrayOf(DocumentsContract.Document.COLUMN_DISPLAY_NAME),
                null,
                null,
                null,
            )?.use { cursor ->
                while (cursor.moveToNext()) {
                    cursor.getString(0)?.let { names.add(it) }
                }
            }
        } catch (_: Exception) {
            return emptySet()
        }
        return names
    }

    private fun sanitizeName(name: String, fallback: String): String {
        val safe = name.replace(Regex("[/\\\\:*?\"<>|]"), "_").trim()
        return safe.ifBlank { fallback }
    }

    private fun mimeFor(file: File): String {
        val extension = file.extension.lowercase(Locale.ROOT)
        if (extension.isEmpty()) return "application/octet-stream"
        // Providers may append an extension when the MIME type does not match
        // the display name. Use Android's map and keep octet-stream for unknown
        // extensions so the original filename survives.
        return MimeTypeMap.getSingleton().getMimeTypeFromExtension(extension)
            ?: "application/octet-stream"
    }

    private companion object {
        const val REQUEST_PICK = 0x5D01
        const val REQUEST_STORAGE = 0x5D02
        const val RESET_REQUEST = 0x5D03
        const val REQUEST_RECEIVE_FOLDER = 0x5D04
        const val REQUEST_NOTIFICATIONS = 0x5D05
    }
}
