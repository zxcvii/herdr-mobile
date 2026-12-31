package dev.herdrmobile.herdr_mobile

import android.content.ActivityNotFoundException
import android.content.Intent
import android.net.Uri
import android.os.Build
import android.os.Bundle
import android.provider.DocumentsContract
import android.provider.Settings
import android.system.ErrnoException
import android.system.OsConstants
import android.view.View
import android.view.ViewTreeObserver
import android.webkit.MimeTypeMap
import androidx.core.content.FileProvider
import com.dexterous.flutterlocalnotifications.ForegroundService
import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel
import java.io.File
import java.io.IOException

/**
 * Flutter syncs the keyboard's animation with the window's insets from API 30
 * (`TextInputPlugin` installs `ImeSyncDeferringInsetsCallback` there) and stops
 * taking the navigation bar off them from API 35. Only in between is the bug
 * below reachable; everywhere else this activity is a plain `FlutterActivity`.
 */
private val engineSubtractsNavigationBar = Build.VERSION.SDK_INT in 30..34

/** What the save dialog's answer comes back as, and nobody else's. */
private const val saveRequest = 0x5A4E

class MainActivity : FlutterActivity() {
    /**
     * The save dialog `dev.herdrmobile/save` is waiting on: one at a time, and
     * answered when the person comes back from Android's own document picker.
     */
    private var pendingSave: MethodChannel.Result? = null

    override fun onCreate(savedInstanceState: Bundle?) {
        super.onCreate(savedInstanceState)
        if (!engineSubtractsNavigationBar) return
        // Flutter clears the flag when Dart asks for edge to edge, and on every
        // resume; whenever the window lays out, put it back.
        window.decorView.viewTreeObserver.addOnGlobalLayoutListener(
            ViewTreeObserver.OnGlobalLayoutListener { layoutBehindNavigationBar() },
        )
    }

    override fun onPostResume() {
        super.onPostResume()
        if (engineSubtractsNavigationBar) layoutBehindNavigationBar()
    }

    /**
     * Android's document picker answers here. `FlutterActivity` is a plain
     * `Activity` (not a `ComponentActivity`), so the newer result registry is
     * out of reach and this door is the one it has; the embedding's own plugins
     * use it too, hence `super` first.
     */
    @Deprecated("FlutterActivity has no activity result registry to use instead.")
    override fun onActivityResult(requestCode: Int, resultCode: Int, data: Intent?) {
        super.onActivityResult(requestCode, resultCode, data)
        if (requestCode != saveRequest) return
        val waiting = pendingSave ?: return
        pendingSave = null
        val picked = data?.data
        if (resultCode != RESULT_OK || picked == null) {
            waiting.success(null)
        } else {
            waiting.success(mapOf("uri" to picked.toString(), "name" to folderNameOf(picked)))
        }
    }

    /**
     * The quiet "Watching N agents" notice (flutter_local_notifications'
     * service) stands for the connections this activity's Dart isolate holds.
     * Whenever the activity goes for good (finished by Back, or destroyed by
     * the system while the app is in the background: `isFinishing` is false
     * then, and the service would keep an empty process alive) the isolate and
     * its connections are gone, so the notice must go too. A configuration
     * change recreates the activity around the same engine: that one stays.
     */
    override fun onDestroy() {
        if (!isChangingConfigurations) stopService(Intent(this, ForegroundService::class.java))
        super.onDestroy()
    }

    /**
     * Back at the app's root would finish the activity and end the engine. While
     * agents are watched Dart asks for the task to go to the background
     * instead, as Home does.
     */
    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, "dev.herdrmobile/task")
            .setMethodCallHandler { call, result ->
                when (call.method) {
                    "moveTaskToBack" -> result.success(moveTaskToBack(true))
                    // Android 13+ confirms a clipboard write itself.
                    "sdkInt" -> result.success(android.os.Build.VERSION.SDK_INT)
                    else -> result.notImplemented()
                }
            }
        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, "dev.herdrmobile/update")
            .setMethodCallHandler { call, result ->
                when (call.method) {
                    "install" -> installApk(call.argument<String>("path"), result)
                    else -> result.notImplemented()
                }
            }
        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, "dev.herdrmobile/save")
            .setMethodCallHandler { call, result ->
                when (call.method) {
                    "pick" -> pickSaveFolder(call.argument<String>("name"), result)
                    "write" -> writeIntoFolder(call.argument<String>("path"), call.argument<String>("uri"), result)
                    else -> result.notImplemented()
                }
            }
    }

    /**
     * Opens Android's package installer on a downloaded release APK. Without
     * the "Install unknown apps" permission for this app (Android 8+) the page
     * that grants it opens instead, and Dart says so; the person taps Install
     * again afterwards. The file is shared through [UpdateFileProvider], which
     * serves the `updates/` cache folder and nothing else.
     */
    private fun installApk(path: String?, result: MethodChannel.Result) {
        // Only a verified, renamed release APK: never a `.part` or another file.
        if (path == null || !File(path).name.matches(Regex("herdr-mobile-\\d+\\.\\d+\\.\\d+\\.apk"))) {
            return result.error("install", "There is no update file to install. Download it again.", null)
        }
        try {
            if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O && !packageManager.canRequestPackageInstalls()) {
                startActivity(
                    Intent(Settings.ACTION_MANAGE_UNKNOWN_APP_SOURCES, Uri.parse("package:$packageName")),
                )
                return result.success("needsPermission")
            }
            val uri = FileProvider.getUriForFile(this, "$packageName.updates", File(path))
            startActivity(
                Intent(Intent.ACTION_VIEW)
                    .setDataAndType(uri, "application/vnd.android.package-archive")
                    .addFlags(Intent.FLAG_GRANT_READ_URI_PERMISSION),
            )
            result.success("started")
        } catch (e: IllegalArgumentException) {
            result.error("install", "The update file is not where herdr keeps updates. Download it again.", null)
        } catch (e: ActivityNotFoundException) {
            result.error("install", "This phone has no installer that can open the update.", null)
        }
    }

    /**
     * Asks where a file that is already on the phone should be kept, through
     * Android's own document picker (Storage Access Framework): every folder the
     * person can write, SD card included, without a storage permission. The
     * file's own name and type fill the dialog, and its first place is Downloads
     * where the build's file manager knows that document.
     */
    private fun pickSaveFolder(name: String?, result: MethodChannel.Result) {
        if (pendingSave != null) return result.error("busy", "A save is already asking for a folder.", null)
        val suggested = name?.takeIf { it.isNotBlank() } ?: "file"
        val extension = suggested.substringAfterLast('.', "").lowercase()
        val mime = MimeTypeMap.getSingleton().getMimeTypeFromExtension(extension) ?: "application/octet-stream"
        val ask =
            Intent(Intent.ACTION_CREATE_DOCUMENT)
                .addCategory(Intent.CATEGORY_OPENABLE)
                .setType(mime)
                .putExtra(Intent.EXTRA_TITLE, suggested)
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) {
            downloadsDocument()?.let { ask.putExtra(DocumentsContract.EXTRA_INITIAL_URI, it) }
        }
        pendingSave = result
        try {
            @Suppress("DEPRECATION")
            startActivityForResult(ask, saveRequest)
        } catch (e: ActivityNotFoundException) {
            pendingSave = null
            result.error("noPicker", "This phone has no file manager to save into.", null)
        }
    }

    /**
     * Writes the copy into the place the person picked, off the UI thread: a
     * video is hundreds of megabytes. A write that fails takes its half file
     * back out, so nothing is left looking like a whole one; the copy on the
     * phone stays where it is for another try.
     */
    private fun writeIntoFolder(path: String?, uriText: String?, result: MethodChannel.Result) {
        if (path == null || uriText == null) return result.error("write", "There is no file to save.", null)
        val source = File(path)
        if (!source.isFile) return result.error("write", "The copy to save is gone. Save it again.", null)
        val destination = Uri.parse(uriText)
        Thread {
            var failure: String? = null
            try {
                val out = contentResolver.openOutputStream(destination, "w")
                if (out == null) throw IOException("no output stream")
                out.use { sink -> source.inputStream().use { it.copyTo(sink, 1 shl 16) } }
            } catch (e: Exception) {
                failure = if (isOutOfSpace(e)) "noSpace" else "failed"
                runCatching { contentResolver.delete(destination, null, null) }
            }
            val problem = failure
            runOnUiThread {
                if (problem == null) {
                    result.success("saved")
                } else {
                    result.error(problem, wordsFor(problem), null)
                }
            }
        }.apply { isDaemon = true }.start()
    }

    /** Downloads in the build's file manager, when it knows that document. */
    private fun downloadsDocument(): Uri? =
        runCatching {
            DocumentsContract.buildDocumentUri("com.android.externalstorage.documents", "primary:Download")
        }.getOrNull()

    /**
     * The folder the created document sits in: `ACTION_CREATE_DOCUMENT` answers
     * with the document itself (the file it just made), not the place it went,
     * so a toast naming that would name the file twice. A provider whose ids are
     * not paths (Downloads through MediaStore) names no folder, and the app says
     * only that it saved.
     */
    private fun folderNameOf(uri: Uri): String? {
        val id = runCatching { DocumentsContract.getDocumentId(uri) }.getOrNull() ?: return null
        val parentId = id.substringBeforeLast('/', missingDelimiterValue = "")
        if (parentId.isEmpty()) return null
        val parent = DocumentsContract.buildDocumentUri(uri.authority ?: return null, parentId)
        return displayNameOf(parent)
    }

    /** The name the picker's own folder shows, when the provider can say. */
    private fun displayNameOf(uri: Uri): String? {
        val shown =
            runCatching {
                contentResolver
                    .query(uri, arrayOf(DocumentsContract.Document.COLUMN_DISPLAY_NAME), null, null, null)
                    ?.use { row -> if (row.moveToFirst()) row.getString(0) else null }
            }.getOrNull()
        return shown ?: uri.lastPathSegment?.substringAfterLast(':')?.substringAfterLast('/')
    }

    private fun wordsFor(problem: String): String = when (problem) {
        "noSpace" -> "The phone is out of space."
        else -> "The file couldn\u2019t be written to that folder."
    }

    /** Out of space anywhere under the failure: the errno, or the message. */
    private fun isOutOfSpace(error: Throwable): Boolean {
        var at: Throwable? = error
        while (at != null) {
            if (at is ErrnoException && at.errno == OsConstants.ENOSPC) return true
            val words = at.message
            if (words != null && (words.contains("ENOSPC") || words.contains("No space left"))) return true
            at = at.cause
        }
        return false
    }

    /**
     * Flutter 3.44+ draws edge to edge with `setDecorFitsSystemWindows(false)`
     * and leaves the legacy layout flags at 0. Its keyboard animation sync still
     * reads "no LAYOUT_HIDE_NAVIGATION" as "the navigation bar is not under the
     * view" and takes the bar's height off every animated inset, while the
     * inset it reports once the keyboard has settled keeps it. The layout then
     * runs one bar's height (48 dp here) short during the whole animation and
     * snaps on the last frame (flutter/flutter#190974, #191094).
     *
     * The window already extends under the bar, so the flag changes no layout
     * (the padding the app sees is the same with and without it): it only makes
     * the engine report the system's insets as they are. Remove it once an
     * engine with the fix ships.
     */
    @Suppress("DEPRECATION")
    private fun layoutBehindNavigationBar() {
        val decor = window.decorView
        val flags = decor.systemUiVisibility
        if (flags and View.SYSTEM_UI_FLAG_LAYOUT_HIDE_NAVIGATION == 0) {
            decor.systemUiVisibility = flags or View.SYSTEM_UI_FLAG_LAYOUT_HIDE_NAVIGATION
        }
    }
}
