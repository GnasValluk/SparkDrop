package app.sparkdrop.sparkdrop

import android.Manifest
import android.app.AlarmManager
import android.app.NotificationManager
import android.app.PendingIntent
import android.content.ActivityNotFoundException
import android.content.ContentValues
import android.content.Intent
import android.content.pm.PackageManager
import android.media.MediaScannerConnection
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
import java.util.concurrent.atomic.AtomicBoolean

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
    private val pendingPublishes = ArrayDeque<PendingPublish>()
    private val activePublishes = mutableSetOf<ActivePublish>()
    private val pendingPrepareResults = mutableListOf<MethodChannel.Result>()
    /// Canonical staging sources this process already copied to a visible
    /// destination. Cleanup only deletes sources that appear here.
    private val verifiedPublishes = mutableSetOf<String>()
    private var storagePermissionRequestInFlight = false
    private var pendingRoute: String? = null
    private val wifiDirect by lazy { WifiDirectBridge(this) }
    private val wifiDirectPermissionRequest = 4102

    private data class PendingPublish(
        val paths: List<String>,
        val warning: String?,
        val structured: Boolean,
        val result: MethodChannel.Result,
        val targetDir: File? = null,
    )

    private data class PublishTarget(
        val tree: Uri? = null,
        val directory: File? = null,
        val warning: String? = null,
    )

    /// Result of copying one top-level receive source to its destination.
    private data class PublishWrite(
        val saved: List<String>,
        /// Filesystem path, content URI or visible relative path of the copied root.
        val location: String,
        /// True when Rust cannot stat [location] directly.
        val external: Boolean,
        val name: String = "",
    )

    private data class MediaStoreWrite(
        val saved: String,
        val uri: Uri,
    )

    private class ActivePublish(
        val paths: List<String>,
        val warning: String?,
        val structured: Boolean,
        val result: MethodChannel.Result,
        val tree: Uri? = null,
        val targetDir: File? = null,
        val targetLocation: String = "",
    ) {
        val lock = Any()
        var cancelled = false
        var finished = false
        val saved = mutableListOf<String>()
        val failed = mutableListOf<String>()
        val processed = mutableSetOf<String>()
        val mappings = mutableListOf<Map<String, Any?>>()
        var lastError: String? = null
        var permissionDenied = false
        var reply: Any? = null
    }

    /**
     * Deliver at most one reply per channel call. A worker thread may finish
     * after `onDestroy` already failed the pending call; the late reply must
     * be a harmless no-op instead of a second MethodChannel result.
     */
    private class OnceResult(
        private val delegate: MethodChannel.Result,
    ) : MethodChannel.Result {
        private val done = AtomicBoolean(false)

        override fun success(result: Any?) {
            if (done.compareAndSet(false, true)) delegate.success(result)
        }

        override fun error(errorCode: String, errorMessage: String?, errorDetails: Any?) {
            if (done.compareAndSet(false, true)) {
                delegate.error(errorCode, errorMessage, errorDetails)
            }
        }

        override fun notImplemented() {
            if (done.compareAndSet(false, true)) delegate.notImplemented()
        }
    }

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
        channel.setMethodCallHandler { call, rawResult ->
                val result = OnceResult(rawResult)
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
                    "openUrl" -> result.success(
                        openExternalUrl(call.argument<String>("url")),
                    )
                    "cleanupPublished" -> {
                        val paths = call.argument<List<String>>("paths") ?: emptyList()
                        result.success(cleanupPublished(paths))
                    }
                    "saveToDownloads" -> {
                        val paths = call.argument<List<String>>("paths") ?: emptyList()
                        saveToDownloads(paths, result)
                    }
                    "pickReceiveFolder" -> pickReceiveFolder(result)
                    "publishReceived" -> {
                        val paths = call.argument<List<String>>("paths") ?: emptyList()
                        val manual = call.argument<Boolean>("manual") ?: false
                        publishReceived(paths, manual, result)
                    }
                    "receiveFolderName" -> result.success(receiveFolderName())
                    "openReceiveFolder" -> result.success(openReceiveFolder())
                    "prepareReceiveDestination" -> prepareReceiveDestination(
                        result,
                        call.argument<Boolean>("force") ?: false,
                    )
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
        failPendingChannels()
        wifiDirect.stop()
        super.onDestroy()
    }

    /**
     * Complete every MethodChannel result still waiting on a picker or an OS
     * permission prompt. Without this an Activity recreation while a system
     * dialog is open leaves the Dart Future pending forever (a later retry
     * then queues behind it).
     */
    private fun failPendingChannels() {
        pendingPick?.let { result ->
            pendingPick = null
            pendingFolders = false
            result.error("destroyed", "activity destroyed", null)
        }
        pendingReceiveFolder?.let { result ->
            pendingReceiveFolder = null
            result.error("destroyed", "activity destroyed", null)
        }
        val prepares = pendingPrepareResults.toList()
        pendingPrepareResults.clear()
        for (result in prepares) {
            result.error("destroyed", "activity destroyed", null)
        }
        storagePermissionRequestInFlight = false
        val queued = pendingPublishes.toList()
        pendingPublishes.clear()
        for (pending in queued) {
            val outcome = mapOf(
                "saved" to emptyList<String>(),
                "failed" to pending.paths,
                "error" to "activity_destroyed",
                "permissionDenied" to false,
                "warning" to pending.warning,
                "published" to emptyList<Map<String, Any?>>(),
                "target" to (pending.targetDir?.absolutePath ?: ""),
            )
            if (pending.structured) pending.result.success(outcome)
            else pending.result.success(emptyList<String>())
        }
        val active = synchronized(activePublishes) {
            activePublishes.toList().also { activePublishes.clear() }
        }
        for (publish in active) {
            val reply: Any? = synchronized(publish.lock) {
                if (!publish.finished) {
                    publish.cancelled = true
                    publish.finished = true
                    val remaining = publish.paths.filterNot { it in publish.processed }
                    publish.failed.addAll(remaining)
                    publish.lastError = "activity_destroyed"
                    publish.reply = if (publish.structured) {
                        publishOutcome(publish)
                    } else {
                        emptyList<String>()
                    }
                }
                publish.reply
            }
            if (reply != null) publish.result.success(reply)
        }
    }

    private fun publishOutcome(publish: ActivePublish): Map<String, Any?> = mapOf(
        "saved" to publish.saved.toList(),
        "failed" to publish.failed.toList(),
        "error" to publish.lastError,
        "permissionDenied" to publish.permissionDenied,
        "warning" to publish.warning,
        "published" to publish.mappings.toList(),
        "target" to publish.targetLocation,
    )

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

    private fun receiveStagingRoot(): File {
        val staging = getExternalFilesDir(Environment.DIRECTORY_DOWNLOADS)
            ?: File(filesDir, "received")
        return File(staging, "SparkDrop")
    }

    private fun paths(): Map<String, String> {
        val data = filesDir.absolutePath
        val cache = cacheDir.absolutePath
        // On legacy Android (<= 9) with storage permission the receive root is
        // the user's visible folder directly, so Rust writes each file once
        // instead of writing app-private staging and copying the whole payload
        // a second time. On newer Android (or without permission) Rust writes
        // into app-private external storage; completed receives are then
        // published to the visible folder through SAF/MediaStore.
        val staging = receiveStagingRoot().apply { mkdirs() }
        val direct = directReceiveRoot()
        val receive = direct ?: staging
        val publicDownloads = publicDownloadsRoot()
        return mapOf(
            "dataDir" to data,
            "cacheDir" to cache,
            "receiveDir" to receive.absolutePath,
            "stagingDir" to staging.absolutePath,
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

    private fun legacyStorageGranted(): Boolean =
        Build.VERSION.SDK_INT <= Build.VERSION_CODES.P &&
            checkSelfPermission(Manifest.permission.WRITE_EXTERNAL_STORAGE) ==
            PackageManager.PERMISSION_GRANTED

    /** Create [dir] if needed and return it only when it is writable. */
    private fun writableDirectory(dir: File?): File? {
        if (dir == null) return null
        return try {
            if (!dir.isDirectory && !dir.mkdirs() && !dir.isDirectory) return null
            if (!dir.canWrite()) return null
            dir
        } catch (_: SecurityException) {
            null
        }
    }

    /**
     * Final filesystem folder Rust can write into directly, or null when the
     * receive must stage privately (scoped storage or a non-mappable SAF tree).
     */
    private fun directReceiveRoot(): File? {
        if (!legacyStorageGranted()) return null
        val saved = savedReceiveTreeUri() ?: return writableDirectory(publicDownloadsRoot())
        val tree = storedReceiveTree()
        val mapped = treeFilesystemRoot(tree ?: saved)
        if (mapped != null) {
            // A mapped folder that cannot be created/written would make every
            // receive fail in Rust; fall back to staging (which can still
            // publish through the live SAF tree when one exists).
            return writableDirectory(mapped)
        }
        // A live SAF tree backed by a cloud/other provider can only be written
        // through its document URI after staging, so keep the staging flow.
        if (tree != null) return null
        // The grant is gone and the URI cannot be mapped; publishReceived falls
        // back to public Downloads, so receive there directly as well.
        return writableDirectory(publicDownloadsRoot())
    }

    private fun receiveFolderName(): String {
        val prefs = onboardingPrefs()
        val savedTree = savedReceiveTreeUri()
        if (savedTree != null &&
            storedReceiveTree() == null &&
            treeFilesystemRoot(savedTree) == null
        ) {
            // The persisted SAF grant is gone (revoked, or a vendor provider
            // on Android 7 never persisted it) and the URI cannot be mapped to
            // a filesystem folder. Drop the stale selection so the settings
            // label matches the public Downloads fallback that publishReceived
            // actually uses.
            prefs.edit()
                .remove("receive_tree")
                .remove("receive_folder_name")
                .apply()
            transientReceiveTree = null
            return "Download/SparkDrop"
        }
        return prefs.getString("receive_folder_name", null)
            ?.takeIf { it.isNotBlank() }
            ?: "Download/SparkDrop"
    }

    /**
     * Ask for legacy storage access at startup on Android 7-9. Even when a SAF
     * tree is selected we need WRITE_EXTERNAL_STORAGE for the mapped-path
     * fallback and direct receive on providers that do not persist their URI
     * grant (common on Android 7). The MethodChannel result completes after
     * the prompt so Dart can switch the node's receive_dir to the visible path
     * without restarting the app.
     */
    private fun prepareReceiveDestination(
        result: MethodChannel.Result? = null,
        force: Boolean = false,
    ) {
        if (needsLegacyStoragePermission() &&
            (
                force ||
                    !onboardingPrefs().getBoolean("storage_permission_requested", false)
                )
        ) {
            onboardingPrefs().edit().putBoolean("storage_permission_requested", true).apply()
            result?.let { pendingPrepareResults.add(it) }
            if (!storagePermissionRequestInFlight) {
                storagePermissionRequestInFlight = true
                requestPermissions(
                    arrayOf(Manifest.permission.WRITE_EXTERNAL_STORAGE),
                    REQUEST_STORAGE,
                )
            }
            return
        }
        result?.success(true)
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
            (it.uri == uri || it.uri.toString() == uri.toString()) &&
                it.isWritePermission
        }
        if (persisted) return uri
        return uri.takeIf { it.toString() == transientReceiveTree?.toString() }
    }

    /**
     * Resolve a tree URI into a filesystem directory when the backing provider
     * exposes shared storage directly. External storage tree URIs look like
     * `primary:Download/SparkDrop` or `<volume-id>:Folder`, which map to
     * `/storage/emulated/0/...` (plus the matching secondary volume). This is
     * the safety net for Android 7 providers that do not keep the persisted
     * SAF grant across process restarts: with WRITE_EXTERNAL_STORAGE the user's
     * chosen folder still receives the files.
     */
    private fun treeFilesystemRoot(uri: Uri): File? {
        if (uri.scheme == "file") return uri.path?.takeIf { it.isNotBlank() }?.let(::File)
        if (uri.authority == "com.android.externalstorage.documents") {
            val docId = runCatching { DocumentsContract.getTreeDocumentId(uri) }
                .getOrNull() ?: return null
            return externalStorageFile(docId)
        }
        // Some Android 7 Downloads/Media pickers expose raw filesystem paths as
        // `raw:/storage/emulated/0/...` document ids.
        val docId = runCatching {
            DocumentsContract.getTreeDocumentId(uri)
        }.getOrNull() ?: runCatching {
            DocumentsContract.getDocumentId(uri)
        }.getOrNull() ?: return null
        if (docId.startsWith("raw:/")) return File(docId.removePrefix("raw:"))
        return null
    }

    private fun externalStorageFile(docId: String): File? {
        val separator = docId.indexOf(':')
        if (separator < 0) return null
        val volume = docId.substring(0, separator)
        val relative = docId.substring(separator + 1).trim('/')
        val root = if (volume.equals("primary", ignoreCase = true)) {
            Environment.getExternalStorageDirectory()
        } else {
            findVolumeRoot(volume) ?: return null
        }
        val target = if (relative.isBlank()) root else File(root, relative)
        val canonicalRoot = runCatching { root.canonicalFile }.getOrNull() ?: return null
        val canonical = runCatching { target.canonicalFile }.getOrNull() ?: return null
        if (canonical != canonicalRoot &&
            !canonical.path.startsWith(canonicalRoot.path + File.separator)
        ) {
            return null
        }
        return canonical
    }

    /**
     * Direct filesystem path for a picked document, when the provider is local
     * storage and the app has legacy read access. Sending this path avoids
     * copying the whole file/folder into `cacheDir/picked` before transfer.
     */
    private fun pickedFilesystemPath(uri: Uri): String? {
        if (!legacyReadGranted()) return null
        if (uri.scheme == "file") {
            return uri.path?.takeIf { it.isNotBlank() }?.let(::File)?.absolutePath
        }
        if (uri.authority == "com.android.externalstorage.documents") {
            val docId = runCatching { DocumentsContract.getDocumentId(uri) }
                .getOrNull() ?: return null
            return externalStorageFile(docId)?.absolutePath
        }
        // Downloads/Media providers on Android 7 can hand out raw filesystem
        // ids such as `raw:/storage/emulated/0/Download/photo.jpg`.
        val docId = runCatching { DocumentsContract.getDocumentId(uri) }.getOrNull()
            ?: return null
        if (docId.startsWith("raw:/")) {
            return runCatching { File(docId.removePrefix("raw:")).canonicalPath }
                .getOrNull()
        }
        return null
    }

    private fun legacyReadGranted(): Boolean =
        Build.VERSION.SDK_INT <= Build.VERSION_CODES.P &&
            (checkSelfPermission(Manifest.permission.READ_EXTERNAL_STORAGE) ==
                PackageManager.PERMISSION_GRANTED ||
                checkSelfPermission(Manifest.permission.WRITE_EXTERNAL_STORAGE) ==
                    PackageManager.PERMISSION_GRANTED)

    private fun findVolumeRoot(volume: String): File? {
        val marker = "/Android/"
        for (dir in getExternalFilesDirs(null)) {
            if (dir == null) continue
            val path = dir.absolutePath
            if (!path.startsWith("/storage/$volume/")) continue
            val index = path.indexOf(marker)
            if (index > 0) return File(path.substring(0, index))
        }
        return File("/storage", volume).takeIf { it.isDirectory }
    }

    /**
     * Pick the destination for a completed receive. A live SAF grant wins;
     * otherwise an external-storage tree is still usable through its mapped
     * filesystem directory. Only an unreachable provider counts as lost.
     */
    private fun currentReceiveTarget(): PublishTarget {
        val tree = storedReceiveTree()
        if (tree != null) return PublishTarget(tree = tree)
        val saved = savedReceiveTreeUri()
            ?: return PublishTarget()
        val mapped = treeFilesystemRoot(saved)
            ?: return PublishTarget(warning = "folder_permission_lost")
        return PublishTarget(directory = mapped)
    }

    /**
     * Takes a persistable write grant. Some Android 7 pickers report only a
     * partial `data.flags`, so retry with both read and write before falling
     * back to the session-only grant.
     */
    private fun persistTreePermission(uri: Uri, grantedFlags: Int): Boolean {
        val fullFlags = Intent.FLAG_GRANT_READ_URI_PERMISSION or
            Intent.FLAG_GRANT_WRITE_URI_PERMISSION
        // Try the full read+write grant first even when the picker reported
        // only one flag: some Android 7 pickers return a partial `data.flags`
        // yet accept the combined persistable grant.
        val candidates = if (grantedFlags == 0 || grantedFlags == fullFlags) {
            listOf(fullFlags)
        } else {
            listOf(fullFlags, grantedFlags)
        }
        for (flags in candidates) {
            try {
                contentResolver.takePersistableUriPermission(uri, flags)
                val persisted = contentResolver.persistedUriPermissions.any {
                    (it.uri == uri || it.uri.toString() == uri.toString()) &&
                        it.isWritePermission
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
            .remove("storage_permission_denied")
            .remove("storage_permission_requested")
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
            reply.success(
                mapOf(
                    "uri" to uri.toString(),
                    "name" to name,
                    "persisted" to persisted,
                ),
            )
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
                if (tree) {
                    val root = uris.first()
                    val direct = if (legacyReadGranted()) {
                        treeFilesystemRoot(root)?.takeIf { it.isDirectory && it.canRead() }
                    } else {
                        null
                    }
                    listOf(direct?.absolutePath ?: copyTree(root))
                } else {
                    uris.mapNotNull { uri ->
                        val direct = pickedFilesystemPath(uri)
                            ?.let(::File)
                            ?.takeIf { it.isFile && it.canRead() }
                        direct?.absolutePath ?: copyFile(uri)
                    }
                }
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
        if (DocumentsContract.isTreeUri(uri)) {
            val docId = runCatching { DocumentsContract.getTreeDocumentId(uri) }.getOrNull()
            val relative = docId?.substringAfter(':', docId)?.trim('/')
            if (!relative.isNullOrBlank()) return relative.substringAfterLast('/')
        }
        return uri.lastPathSegment
    }

    /**
     * Open the user's receive destination, never the app-private staging
     * folder. SAF trees are opened through their document URI; a mapped or
     * default directory falls back to the FileProvider intent.
     */
    private fun openReceiveFolder(): Boolean {
        val target = currentReceiveTarget()
        val tree = target.tree
        if (tree != null) {
            try {
                val rootId = DocumentsContract.getTreeDocumentId(tree)
                val document = DocumentsContract.buildDocumentUriUsingTree(tree, rootId)
                val intent = Intent(Intent.ACTION_VIEW).apply {
                    setDataAndType(document, DocumentsContract.Document.MIME_TYPE_DIR)
                    addFlags(
                        Intent.FLAG_GRANT_READ_URI_PERMISSION or
                            Intent.FLAG_ACTIVITY_NEW_TASK,
                    )
                }
                startActivity(intent)
                return true
            } catch (_: Exception) {
                // Fall through to a filesystem-safe attempt below.
            }
        }
        val directory = target.directory
            ?: tree?.let { treeFilesystemRoot(it) }
            ?: publicDownloadsRoot()
        if (!directory.isDirectory && !directory.mkdirs()) return false
        return try {
            openPath(directory.absolutePath)
        } catch (_: Exception) {
            false
        }
    }

    private fun openExternalUrl(url: String?): Boolean {
        if (url.isNullOrBlank()) return false
        val uri = runCatching { Uri.parse(url) }.getOrNull() ?: return false
        if (uri.scheme != "https" && uri.scheme != "http") return false
        return try {
            startActivity(
                Intent(Intent.ACTION_VIEW, uri)
                    .addFlags(Intent.FLAG_ACTIVITY_NEW_TASK),
            )
            true
        } catch (_: ActivityNotFoundException) {
            false
        }
    }

    /**
     * Delete staging source roots that were verified copied to a visible
     * destination. Only paths strictly inside the Android staging folder and
     * recorded by a successful publish in this process are touched.
     */
    private fun stagingPathIfInside(path: String): String? {
        val root = runCatching { receiveStagingRoot().canonicalFile }.getOrNull()
            ?: return null
        val source = runCatching { File(path).canonicalFile }.getOrNull()
            ?: return null
        val prefix = root.path + File.separator
        if (source.path == root.path || !source.path.startsWith(prefix)) {
            return null
        }
        return source.path
    }

    private fun cleanupPublished(paths: List<String>): Int {
        var removed = 0
        for (path in paths) {
            val canonical = stagingPathIfInside(path) ?: continue
            val verified = synchronized(verifiedPublishes) {
                canonical in verifiedPublishes
            }
            if (!verified) continue
            val source = File(canonical)
            val deleted = if (!source.exists()) {
                true
            } else {
                runCatching {
                    if (source.isDirectory) source.deleteRecursively() else source.delete()
                }.getOrDefault(false)
            }
            if (!deleted) continue
            synchronized(verifiedPublishes) {
                verifiedPublishes.remove(canonical)
            }
            removed += 1
        }
        return removed
    }

    private fun openPath(path: String): Boolean {
        if (path.startsWith("content://")) {
            val uri = runCatching { Uri.parse(path) }.getOrNull() ?: return false
            return openContentUri(uri)
        }
        val rawPath = if (path.startsWith("file://")) {
            runCatching { Uri.parse(path).path }.getOrNull() ?: return false
        } else {
            path
        }
        var file = File(rawPath)
        if (!file.exists() && rawPath.startsWith("Download/")) {
            val candidate = File(
                Environment.getExternalStoragePublicDirectory(
                    Environment.DIRECTORY_DOWNLOADS,
                ),
                rawPath.removePrefix("Download/"),
            )
            if (candidate.exists()) file = candidate
        }
        if (!file.exists()) return false
        val authority = "$packageName.fileprovider"
        val uri = try {
            FileProvider.getUriForFile(this, authority, file)
        } catch (_: IllegalArgumentException) {
            // A vendor picker can point outside the FileProvider roots even
            // when the folder exists; report failure instead of crashing.
            return false
        }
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
     * Open a SAF document URI or MediaStore URI that was recorded as the
     * visible destination of a published receive.
     */
    private fun openContentUri(uri: Uri): Boolean {
        // A tree URI (or the tree's root document URI) opens the folder itself;
        // a document URI under that tree must open the actual file/folder.
        val treeId = runCatching { DocumentsContract.getTreeDocumentId(uri) }.getOrNull()
        val docId = runCatching { DocumentsContract.getDocumentId(uri) }.getOrNull()
        val target = if (treeId != null && (docId == null || docId == treeId)) {
            DocumentsContract.buildDocumentUriUsingTree(uri, treeId)
        } else {
            uri
        }
        val resolvedType = runCatching { contentResolver.getType(target) }.getOrNull()
        val isDir = resolvedType == DocumentsContract.Document.MIME_TYPE_DIR ||
            runCatching {
                contentResolver.query(
                    target,
                    arrayOf(DocumentsContract.Document.COLUMN_MIME_TYPE),
                    null,
                    null,
                    null,
                )?.use { cursor ->
                    cursor.moveToFirst() &&
                        cursor.getString(0) == DocumentsContract.Document.MIME_TYPE_DIR
                } ?: false
            }.getOrDefault(false)
        val intent = Intent(Intent.ACTION_VIEW).apply {
            when {
                resolvedType != null && resolvedType.isNotEmpty() -> {
                    setDataAndType(target, resolvedType)
                }
                isDir -> setDataAndType(
                    target,
                    DocumentsContract.Document.MIME_TYPE_DIR,
                )
                else -> data = target
            }
            addFlags(Intent.FLAG_GRANT_READ_URI_PERMISSION or Intent.FLAG_ACTIVITY_NEW_TASK)
        }
        return try {
            startActivity(intent)
            true
        } catch (_: Exception) {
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
        enqueuePublish(
            paths = paths,
            warning = null,
            structured = false,
            allowPrompt = true,
            result = result,
        )
    }

    /**
     * Publish a completed receive into the folder the user chose, or into
     * public Downloads/SparkDrop when no usable SAF tree exists. The Rust
     * receiver keeps writing to app-private storage; this copy is what makes
     * the files visible to every file manager.
     *
     * Returns a structured outcome so Dart never mistakes an empty result for
     * success and can retry the sources that are still missing on disk.
     */
    private fun publishReceived(
        paths: List<String>,
        manual: Boolean,
        result: MethodChannel.Result,
    ) {
        if (paths.isEmpty()) {
            result.success(
                mapOf(
                    "saved" to emptyList<String>(),
                    "failed" to emptyList<String>(),
                    "error" to null,
                    "permissionDenied" to false,
                    "warning" to null,
                    "published" to emptyList<Map<String, Any?>>(),
                    "target" to "",
                ),
            )
            return
        }
        val target = currentReceiveTarget()
        val deniedBefore = onboardingPrefs().getBoolean("storage_permission_denied", false)
        enqueuePublish(
            paths = paths,
            warning = target.warning,
            structured = true,
            target = target,
            // Automatic publish asks once; after a denial it reports the
            // failure instead of popping the permission dialog for every file.
            // A manual export or "Save to Downloads" retries the prompt.
            allowPrompt = manual || !deniedBefore,
            result = result,
        )
    }

    private fun enqueuePublish(
        paths: List<String>,
        warning: String?,
        structured: Boolean,
        allowPrompt: Boolean,
        result: MethodChannel.Result,
        target: PublishTarget? = null,
    ) {
        // A SAF tree grant is independent from WRITE_EXTERNAL_STORAGE. Asking
        // for the legacy permission on Android 7-9 while a tree is active made
        // a denied permission drop files from the folder the user picked.
        val resolved = if (structured) (target ?: currentReceiveTarget()) else PublishTarget()
        val tree = resolved.tree
        val directory = resolved.directory
        val combinedWarning = warning ?: resolved.warning
        if (tree != null) {
            runPublishAsync(paths, tree, null, combinedWarning, structured, result)
            return
        }
        if (directory != null) {
            if (needsLegacyStoragePermission()) {
                if (!allowPrompt) {
                    val outcome = mapOf(
                        "saved" to emptyList<String>(),
                        "failed" to paths,
                        "error" to "permission_denied",
                        "permissionDenied" to true,
                        "warning" to combinedWarning,
                        "published" to emptyList<Map<String, Any?>>(),
                        "target" to "",
                    )
                    if (structured) result.success(outcome)
                    else result.success(emptyList<String>())
                    return
                }
                pendingPublishes.addLast(
                    PendingPublish(paths, combinedWarning, structured, result, directory),
                )
                requestStoragePermissionForQueue()
                return
            }
            runPublishAsync(paths, null, directory, combinedWarning, structured, result)
            return
        }
        if (needsLegacyStoragePermission()) {
            if (!allowPrompt) {
                val outcome = mapOf(
                    "saved" to emptyList<String>(),
                    "failed" to paths,
                    "error" to "permission_denied",
                    "permissionDenied" to true,
                    "warning" to combinedWarning,
                    "published" to emptyList<Map<String, Any?>>(),
                    "target" to "",
                )
                if (structured) result.success(outcome)
                else result.success(emptyList<String>())
                return
            }
            pendingPublishes.addLast(
                PendingPublish(paths, combinedWarning, structured, result),
            )
            requestStoragePermissionForQueue()
            return
        }
        runPublishAsync(paths, null, null, combinedWarning, structured, result)
    }

    private fun requestStoragePermissionForQueue() {
        if (storagePermissionRequestInFlight) return
        if (pendingPublishes.isEmpty()) return
        storagePermissionRequestInFlight = true
        onboardingPrefs().edit().putBoolean("storage_permission_requested", true).apply()
        requestPermissions(
            arrayOf(Manifest.permission.WRITE_EXTERNAL_STORAGE),
            REQUEST_STORAGE,
        )
    }

    private fun needsLegacyStoragePermission(): Boolean =
        Build.VERSION.SDK_INT <= Build.VERSION_CODES.P &&
            checkSelfPermission(Manifest.permission.WRITE_EXTERNAL_STORAGE) !=
            PackageManager.PERMISSION_GRANTED

    private fun runPublishAsync(
        paths: List<String>,
        tree: Uri?,
        targetDir: File?,
        warning: String?,
        structured: Boolean,
        result: MethodChannel.Result,
    ) {
        val targetLocation = when {
            tree != null -> tree.toString()
            targetDir != null -> targetDir.absolutePath
            else -> publicDownloadsRoot().absolutePath
        }
        val publish = ActivePublish(
            paths,
            warning,
            structured,
            result,
            tree,
            targetDir,
            targetLocation,
        )
        synchronized(activePublishes) { activePublishes.add(publish) }
        Thread {
            try {
                for (path in paths) {
                    val cancelled = synchronized(publish.lock) { publish.cancelled }
                    if (cancelled) break
                    val source = File(path)
                    if (!source.exists()) {
                        synchronized(publish.lock) {
                            if (!publish.cancelled) {
                                publish.failed.add(path)
                                publish.processed.add(path)
                                publish.lastError = "source_missing"
                            }
                        }
                        continue
                    }
                    try {
                        val written = when {
                            tree != null -> writeViaTree(source, tree)
                            targetDir != null -> copyIntoDirectory(source, targetDir, "")
                            else -> saveToPublicDownloads(source, "")
                        }
                        val ok = written.saved.isNotEmpty()
                        synchronized(publish.lock) {
                            if (!publish.cancelled) {
                                if (!ok) {
                                    publish.failed.add(path)
                                    publish.lastError = "write_failed"
                                } else {
                                    publish.saved.addAll(written.saved)
                                    if (publish.structured) {
                                        mappingFor(source, written)?.let {
                                            publish.mappings.add(it)
                                        }
                                    }
                                }
                                publish.processed.add(path)
                            }
                        }
                        if (ok && publish.structured) {
                            val canonical = runCatching {
                                source.canonicalFile.path
                            }.getOrNull()
                            if (canonical != null && stagingPathIfInside(canonical) != null) {
                                synchronized(verifiedPublishes) {
                                    verifiedPublishes.add(canonical)
                                }
                            }
                        }
                    } catch (error: SecurityException) {
                        synchronized(publish.lock) {
                            if (!publish.cancelled) {
                                publish.failed.add(path)
                                publish.processed.add(path)
                                publish.lastError =
                                    error.message ?: "permission_denied"
                                publish.permissionDenied = true
                            }
                        }
                    } catch (error: Exception) {
                        synchronized(publish.lock) {
                            if (!publish.cancelled) {
                                publish.failed.add(path)
                                publish.processed.add(path)
                                publish.lastError = error.message ?: "write_failed"
                            }
                        }
                    }
                }
            } catch (error: Exception) {
                synchronized(publish.lock) {
                    if (!publish.cancelled) {
                        publish.failed.addAll(
                            publish.paths.filterNot { it in publish.processed },
                        )
                        publish.lastError = error.message ?: "write_failed"
                    }
                }
            } finally {
                synchronized(publish.lock) {
                    if (!publish.finished) {
                        publish.finished = true
                        publish.reply = if (publish.structured) {
                            publishOutcome(publish)
                        } else {
                            publish.saved.toList()
                        }
                    }
                }
                val outcome = synchronized(publish.lock) { publish.reply }
                runOnUiThread {
                    if (outcome != null) publish.result.success(outcome)
                    synchronized(activePublishes) { activePublishes.remove(publish) }
                }
            }
        }.start()
    }

    /// Describe how one published root maps to its visible destination so the
    /// Rust store can relocate its media record before staging is deleted.
    private fun mappingFor(source: File, write: PublishWrite): Map<String, Any?>? {
        if (write.location.isBlank()) return null
        val dir = source.isDirectory
        val destination = if (write.external) null else File(write.location)
        val exists = destination?.exists() == true
        val size = if (dir) {
            0L
        } else if (exists) {
            destination?.length() ?: source.length()
        } else {
            source.length()
        }
        val modified = when {
            exists -> destination?.lastModified()?.takeIf { it > 0 } ?: source.lastModified()
            else -> source.lastModified()
        }.takeIf { it > 0 }
        return mapOf(
            "source" to source.absolutePath,
            "path" to write.location,
            "name" to write.name.ifBlank { source.name },
            "size" to size,
            "modified_at" to modified,
            "dir" to dir,
            "external" to write.external,
        )
    }

    /**
     * Copy through a SAF tree, with a filesystem fallback for external storage
     * providers whose grant disappeared between runs. The fallback only runs
     * when the tree URI maps to a real directory and the legacy permission is
     * granted; otherwise the original provider error is reported.
     */
    private fun writeViaTree(source: File, tree: Uri): PublishWrite {
        try {
            return publishToTree(source, tree, "")
        } catch (error: Exception) {
            val fallback = treeFilesystemRoot(tree)
            if (fallback != null && !needsLegacyStoragePermission()) {
                return copyIntoDirectory(source, fallback, "")
            }
            throw error
        }
    }

    override fun onRequestPermissionsResult(
        requestCode: Int,
        permissions: Array<out String>,
        grantResults: IntArray,
    ) {
        super.onRequestPermissionsResult(requestCode, permissions, grantResults)
        if (requestCode != REQUEST_STORAGE) return
        storagePermissionRequestInFlight = false
        val granted = grantResults.firstOrNull() == PackageManager.PERMISSION_GRANTED
        onboardingPrefs().edit()
            .putBoolean("storage_permission_denied", !granted)
            .apply()
        val prepares = pendingPrepareResults.toList()
        pendingPrepareResults.clear()
        for (prepare in prepares) prepare.success(true)
        val queued = pendingPublishes.toList()
        pendingPublishes.clear()
        for (pending in queued) {
            if (granted) {
                runPublishAsync(
                    pending.paths,
                    null,
                    pending.targetDir,
                    pending.warning,
                    pending.structured,
                    pending.result,
                )
            } else {
                val outcome = mapOf(
                    "saved" to emptyList<String>(),
                    "failed" to pending.paths,
                    "error" to "permission_denied",
                    "permissionDenied" to true,
                    "warning" to pending.warning,
                    "published" to emptyList<Map<String, Any?>>(),
                    "target" to "",
                )
                if (pending.structured) {
                    pending.result.success(outcome)
                } else {
                    pending.result.success(emptyList<String>())
                }
            }
        }
    }

    private fun saveToPublicDownloads(source: File, relativeDir: String): PublishWrite {
        val createdUris = mutableListOf<Uri>()
        val createdLegacyPaths = mutableListOf<File>()
        try {
            return writeToPublicDownloads(source, relativeDir, createdUris, createdLegacyPaths)
        } catch (error: Exception) {
            // Roll back everything this publish attempt wrote so a retry starts
            // from a clean destination instead of leaving half a folder or
            // duplicating files as "name (1)".
            for (uri in createdUris.asReversed()) {
                runCatching { contentResolver.delete(uri, null, null) }
            }
            for (path in createdLegacyPaths.asReversed()) {
                runCatching { path.deleteRecursively() }
            }
            throw error
        }
    }

    private fun writeToPublicDownloads(
        source: File,
        relativeDir: String,
        createdUris: MutableList<Uri>,
        createdLegacyPaths: MutableList<File>,
    ): PublishWrite {
        if (!source.exists()) return PublishWrite(emptyList(), "", false)
        if (!source.isDirectory) {
            val dir = relativeDir.ifEmpty { "SparkDrop" }
            if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.Q) {
                val copied = copyToMediaStore(source, dir, createdUris)
                return PublishWrite(
                    saved = listOf(copied.saved),
                    location = copied.uri.toString(),
                    external = true,
                    name = source.name,
                )
            }
            val written = copyToLegacyDownloads(source, dir, createdLegacyPaths)
                ?: return PublishWrite(emptyList(), "", false)
            return PublishWrite(
                saved = listOf(written),
                location = written,
                external = false,
                name = File(written).name,
            )
        }
        val name = source.name.takeIf { it.isNotBlank() } ?: "SparkDrop"
        // Everything published to the default destination belongs under
        // Download/SparkDrop, including received folders.
        val childDir = if (relativeDir.isEmpty()) {
            "SparkDrop/$name"
        } else {
            "$relativeDir/$name"
        }
        val saved = mutableListOf<String>()
        if (Build.VERSION.SDK_INT < Build.VERSION_CODES.Q) {
            val dir = File(
                Environment.getExternalStoragePublicDirectory(
                    Environment.DIRECTORY_DOWNLOADS,
                ),
                childDir,
            )
            if (!dir.isDirectory && !dir.mkdirs()) {
                throw IOException("cannot create Download/$childDir")
            }
            createdLegacyPaths.add(dir)
            saved.add(dir.absolutePath)
        }
        val children = source.listFiles()?.sortedBy { it.name } ?: emptyList()
        for (child in children) {
            saved.addAll(
                writeToPublicDownloads(child, childDir, createdUris, createdLegacyPaths).saved,
            )
        }
        val location: String
        val external: Boolean
        if (children.isEmpty() && Build.VERSION.SDK_INT >= Build.VERSION_CODES.Q) {
            // Scoped storage has no MediaStore row for an empty folder. Try
            // the direct path (some vendors permit it for Download); fail
            // honestly if the folder cannot be made visible.
            val dir = File(
                Environment.getExternalStoragePublicDirectory(
                    Environment.DIRECTORY_DOWNLOADS,
                ),
                childDir,
            )
            if (!dir.isDirectory && !dir.mkdirs()) {
                throw IOException("cannot create empty folder Download/$childDir")
            }
            createdLegacyPaths.add(dir)
            saved.add("Download/$childDir")
            location = dir.absolutePath
            external = false
        } else if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.Q) {
            location = "Download/$childDir"
            external = true
        } else {
            location = File(
                Environment.getExternalStoragePublicDirectory(
                    Environment.DIRECTORY_DOWNLOADS,
                ),
                childDir,
            ).absolutePath
            external = false
        }
        return PublishWrite(saved, location, external, name)
    }

    private fun copyToMediaStore(
        source: File,
        relativeDir: String,
        createdUris: MutableList<Uri>,
    ): MediaStoreWrite {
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
            runCatching { contentResolver.delete(uri, null, null) }
            throw error
        }
        createdUris.add(uri)
        return MediaStoreWrite("$relative/$name", uri)
    }

    private fun copyToLegacyDownloads(
        source: File,
        relativeDir: String,
        createdLegacyPaths: MutableList<File>,
    ): String? {
        val root = Environment.getExternalStoragePublicDirectory(
            Environment.DIRECTORY_DOWNLOADS,
        )
        val targetDir = File(root, relativeDir).apply { mkdirs() }
        if (!targetDir.isDirectory) return null
        val target = uniqueTarget(targetDir, source.name)
        try {
            source.inputStream().use { input ->
                target.outputStream().use { output -> input.copyTo(output) }
            }
        } catch (error: Exception) {
            runCatching { target.delete() }
            throw error
        }
        createdLegacyPaths.add(target)
        // Make the new file visible to gallery/file-manager indexes immediately
        // on Android 7-9, where there is no MediaStore Downloads insert path.
        MediaScannerConnection.scanFile(
            this,
            arrayOf(target.path),
            arrayOf(mimeFor(target)),
            null,
        )
        return target.path
    }

    /**
     * Copy `source` into a SAF tree using DocumentProvider APIs. This never
     * materialises the destination as a filesystem path, so it works for any
     * folder the user picked through the system picker. A few Android 7 OEM
     * pickers return a `file://` tree URI instead; support that directly.
     */
    private fun publishToTree(source: File, treeUri: Uri, relativeDir: String): PublishWrite {
        if (!source.exists()) return PublishWrite(emptyList(), "", false)
        if (treeUri.scheme == "file") {
            val rootPath = treeUri.path ?: throw IOException("selected folder has no path")
            return copyIntoDirectory(source, File(rootPath), relativeDir)
        }
        val rootId = runCatching { DocumentsContract.getTreeDocumentId(treeUri) }
            .getOrNull() ?: throw IOException("selected folder is not a document tree")
        val root = DocumentsContract.buildDocumentUriUsingTree(treeUri, rootId)
        return copyIntoTree(source, treeUri, root, relativeDir)
    }

    private fun copyIntoDirectory(
        source: File,
        targetDir: File,
        relativeDir: String,
    ): PublishWrite {
        if (!targetDir.isDirectory && !targetDir.mkdirs()) {
            throw IOException("selected folder is not writable")
        }
        if (source.isDirectory) {
            val dirName = sanitizeName(source.name, "SparkDrop")
            val target = uniqueTarget(targetDir, dirName)
            if (!target.mkdirs()) throw IOException("cannot create ${target.name}")
            val next = if (relativeDir.isEmpty()) target.name else "$relativeDir/${target.name}"
            try {
                val saved = mutableListOf(next)
                source.listFiles()?.sortedBy { it.name }?.forEach { child ->
                    saved.addAll(copyIntoDirectory(child, target, next).saved)
                }
                return PublishWrite(
                    saved = saved,
                    location = target.absolutePath,
                    external = false,
                    name = target.name,
                )
            } catch (error: Exception) {
                runCatching { target.deleteRecursively() }
                throw error
            }
        }
        val target = uniqueTarget(targetDir, sanitizeName(source.name, "file"))
        try {
            source.inputStream().use { input ->
                target.outputStream().use { output -> input.copyTo(output) }
            }
        } catch (error: Exception) {
            runCatching { target.delete() }
            throw error
        }
        return PublishWrite(
            saved = listOf(if (relativeDir.isEmpty()) target.name else "$relativeDir/${target.name}"),
            location = target.absolutePath,
            external = false,
            name = target.name,
        )
    }

    private fun copyIntoTree(
        source: File,
        treeUri: Uri,
        parent: Uri,
        relativeDir: String,
    ): PublishWrite {
        if (source.isDirectory) {
            val dirName = uniqueDocumentName(treeUri, parent, sanitizeName(source.name, "SparkDrop"))
            val dir = createDocument(treeUri, parent, DocumentsContract.Document.MIME_TYPE_DIR, dirName)
            val next = if (relativeDir.isEmpty()) dirName else "$relativeDir/$dirName"
            try {
                val saved = mutableListOf(next)
                source.listFiles()?.sortedBy { it.name }?.forEach { child ->
                    saved.addAll(copyIntoTree(child, treeUri, dir, next).saved)
                }
                return PublishWrite(
                    saved = saved,
                    location = dir.toString(),
                    external = true,
                    name = dirName,
                )
            } catch (error: Exception) {
                deleteDocumentTree(treeUri, dir)
                throw error
            }
        }
        val name = uniqueDocumentName(treeUri, parent, sanitizeName(source.name, "file"))
        val doc = createDocument(treeUri, parent, mimeFor(source), name)
        try {
            val output = contentResolver.openOutputStream(doc)
                ?: throw IOException("cannot write $name in the selected folder")
            output.use { stream ->
                source.inputStream().use { input -> input.copyTo(stream) }
            }
            return PublishWrite(
                saved = listOf(if (relativeDir.isEmpty()) name else "$relativeDir/$name"),
                location = doc.toString(),
                external = true,
                name = name,
            )
        } catch (error: Exception) {
            runCatching { DocumentsContract.deleteDocument(contentResolver, doc) }
            throw error
        }
    }

    /**
     * Remove a partially copied SAF directory, including children that the
     * provider's deleteDocument may refuse to remove while the folder is not
     * empty. Keeping no partial tree makes the queued retry start cleanly
     * instead of creating `Folder (1)` beside a failed first attempt.
     */
    private fun deleteDocumentTree(treeUri: Uri, document: Uri) {
        val parentId = runCatching { DocumentsContract.getDocumentId(document) }.getOrNull()
        if (parentId != null) {
            val children = DocumentsContract.buildChildDocumentsUriUsingTree(treeUri, parentId)
            val childUris = mutableListOf<Uri>()
            runCatching {
                contentResolver.query(
                    children,
                    arrayOf(DocumentsContract.Document.COLUMN_DOCUMENT_ID),
                    null,
                    null,
                    null,
                )?.use { cursor ->
                    while (cursor.moveToNext()) {
                        cursor.getString(0)?.takeIf { it.isNotBlank() }?.let { childId ->
                            childUris.add(
                                DocumentsContract.buildDocumentUriUsingTree(treeUri, childId),
                            )
                        }
                    }
                }
            }
            for (child in childUris) deleteDocumentTree(treeUri, child)
        }
        runCatching { DocumentsContract.deleteDocument(contentResolver, document) }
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
        // A session-only SAF grant (some Android 7 providers refuse a
        // persistable grant) must survive activity recreation within the same
        // process, not just the first picker result callback.
        @Volatile
        var transientReceiveTree: Uri? = null

        const val REQUEST_PICK = 0x5D01
        const val REQUEST_STORAGE = 0x5D02
        const val RESET_REQUEST = 0x5D03
        const val REQUEST_RECEIVE_FOLDER = 0x5D04
        const val REQUEST_NOTIFICATIONS = 0x5D05
    }
}
