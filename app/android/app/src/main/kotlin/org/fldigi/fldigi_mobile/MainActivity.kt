package org.fldigi.fldigi_mobile

import android.Manifest
import android.content.ActivityNotFoundException
import android.content.ClipData
import android.content.ContentValues
import android.content.Intent
import android.content.pm.PackageManager
import android.media.AudioDeviceCallback
import android.media.AudioDeviceInfo
import android.media.AudioManager
import android.net.Uri
import android.os.Build
import android.os.Bundle
import android.os.Environment
import android.provider.MediaStore
import android.provider.OpenableColumns
import android.provider.Settings
import android.view.WindowManager
import androidx.core.content.FileProvider
import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.EventChannel
import io.flutter.plugin.common.MethodChannel
import java.io.ByteArrayOutputStream
import java.io.File
import java.io.IOException
import java.io.InputStream

class MainActivity : FlutterActivity() {
    private var audioWatcher: AudioDeviceCallback? = null
    private var askedForNotifications = false
    private var pendingMicrophone: MethodChannel.Result? = null
    private var pendingReception: Pair<MethodChannel.Result, String>? = null
    private var pendingLocation: MethodChannel.Result? = null
    private var pendingPicture: MethodChannel.Result? = null
    private var pendingPhoto: Pair<MethodChannel.Result, File>? = null
    private var pendingFile: Pair<MethodChannel.Result, Int>? = null
    private var pendingSave: Pair<MethodChannel.Result, ByteArray>? = null

    override fun onCreate(savedInstanceState: Bundle?) {
        super.onCreate(savedInstanceState)
        // Reception stops when the screen turns off, so keep it on
        window.addFlags(WindowManager.LayoutParams.FLAG_KEEP_SCREEN_ON)
    }

    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        val channel = MethodChannel(flutterEngine.dartExecutor.binaryMessenger, "org.fldigi/platform")
        val watcher = object : AudioDeviceCallback() {
            override fun onAudioDevicesAdded(added: Array<out AudioDeviceInfo>) = changed()
            override fun onAudioDevicesRemoved(removed: Array<out AudioDeviceInfo>) = changed()
            private fun changed() = channel.invokeMethod("audioDevicesChanged", null)
        }
        audioManager.registerAudioDeviceCallback(watcher, null)
        audioWatcher = watcher
        ReceptionService.onStopped = { channel.invokeMethod("receptionStopped", null) }
        EventChannel(flutterEngine.dartExecutor.binaryMessenger, "org.fldigi/position")
            .setStreamHandler(LocationSource(this))
        channel.setMethodCallHandler { call, result ->
                when (call.method) {
                    "requestMicrophone" -> requestMicrophone(result)
                    "requestLocation" -> requestLocation(result)
                    "openLocationSettings" -> {
                        startActivity(Intent(Settings.ACTION_LOCATION_SOURCE_SETTINGS))
                        result.success(null)
                    }
                    "pickPicture" -> pickPicture(result)
                    "startReception" -> startReception(call.arguments as String, result)
                    "updateReception" -> {
                        ReceptionService.update(this, call.arguments as String)
                        result.success(null)
                    }
                    "stopReception" -> {
                        ReceptionService.stop(this)
                        result.success(null)
                    }
                    "notifyPicture" -> {
                        ReceptionService.notifyPicture(
                            this,
                            call.argument("text")!!,
                            call.argument("png")!!,
                        )
                        result.success(null)
                    }
                    "takePicture" -> takePicture(result)
                    "pickFile" -> pickFile(call.argument("maxSize")!!, result)
                    "audioDevices" -> result.success(audioDevices())
                    "filesDir" -> result.success(filesDir.path)
                    "saveFile" -> saveFile(call.argument("name")!!, call.argument("bytes")!!, result)
                    "shareFile" -> shareFile(
                        call.argument("name")!!,
                        call.argument("bytes")!!,
                        call.argument("type") ?: FILE_TYPE,
                        result,
                    )
                    "savePicture" -> try {
                        savePicture(call.argument("name")!!, call.argument("png")!!)
                        result.success(null)
                    } catch (e: IOException) {
                        result.error("io", e.message, null)
                    }
                    else -> result.notImplemented()
                }
            }
    }

    override fun cleanUpFlutterEngine(flutterEngine: FlutterEngine) {
        audioWatcher?.let { audioManager.unregisterAudioDeviceCallback(it) }
        audioWatcher = null
        ReceptionService.onStopped = null
        super.cleanUpFlutterEngine(flutterEngine)
    }

    private fun requestMicrophone(result: MethodChannel.Result) {
        if (checkSelfPermission(Manifest.permission.RECORD_AUDIO) == PackageManager.PERMISSION_GRANTED) {
            result.success(true)
            return
        }
        pendingMicrophone?.success(false)
        pendingMicrophone = result
        requestPermissions(arrayOf(Manifest.permission.RECORD_AUDIO), REQUEST_MIC)
    }

    override fun onRequestPermissionsResult(code: Int, permissions: Array<out String>, results: IntArray) {
        super.onRequestPermissionsResult(code, permissions, results)
        // The approximate location is enough for the network position
        val granted = results.any { it == PackageManager.PERMISSION_GRANTED }
        if (code == REQUEST_MIC) {
            pendingMicrophone?.success(granted)
            pendingMicrophone = null
        }
        if (code == REQUEST_NOTIFICATIONS) {
            pendingReception?.let { (result, text) -> startReception(text, result) }
            pendingReception = null
        }
        if (code == REQUEST_LOCATION) {
            pendingLocation?.success(granted)
            pendingLocation = null
        }
    }

    /** Asks for the notification first; reception works without it as well. */
    private fun startReception(text: String, result: MethodChannel.Result) {
        val permission = Manifest.permission.POST_NOTIFICATIONS
        if (
            Build.VERSION.SDK_INT >= Build.VERSION_CODES.TIRAMISU &&
                checkSelfPermission(permission) != PackageManager.PERMISSION_GRANTED &&
                !askedForNotifications
        ) {
            askedForNotifications = true
            pendingReception = Pair(result, text)
            requestPermissions(arrayOf(permission), REQUEST_NOTIFICATIONS)
            return
        }
        try {
            ReceptionService.start(this, text)
            result.success(true)
        } catch (e: IllegalStateException) {
            // The app is no longer on the screen.
            result.success(false)
        }
    }

    private fun requestLocation(result: MethodChannel.Result) {
        val fine = Manifest.permission.ACCESS_FINE_LOCATION
        if (checkSelfPermission(fine) == PackageManager.PERMISSION_GRANTED) {
            result.success(true)
            return
        }
        pendingLocation?.success(false)
        pendingLocation = result
        requestPermissions(
            arrayOf(fine, Manifest.permission.ACCESS_COARSE_LOCATION),
            REQUEST_LOCATION,
        )
    }

    /** Returns the bytes of a picture file, or null if the user cancels. */
    private fun pickPicture(result: MethodChannel.Result) {
        pendingPicture?.success(null)
        pendingPicture = result
        val intent = Intent(Intent.ACTION_GET_CONTENT)
            .addCategory(Intent.CATEGORY_OPENABLE)
            .setType("image/*")
        startActivityForResult(intent, REQUEST_PICTURE)
    }

    private fun onPicturePicked(uri: Uri?) {
        val result = pendingPicture ?: return
        pendingPicture = null
        try {
            result.success(uri?.let { contentResolver.openInputStream(it)?.use { s -> s.readBytes() } })
        } catch (e: IOException) {
            result.error("io", e.message, null)
        }
    }

    /**
     * Returns the bytes of a photo from the camera app, or null if the user cancels. The camera
     * app takes the photo, so this app needs no camera permission.
     */
    private fun takePicture(result: MethodChannel.Result) {
        pendingPhoto?.first?.success(null)
        val file = File(cacheDir, "camera").apply { mkdirs() }.resolve("photo.jpg")
        file.delete()
        val uri = FileProvider.getUriForFile(this, "$packageName.files", file)
        val intent = Intent(MediaStore.ACTION_IMAGE_CAPTURE)
            .putExtra(MediaStore.EXTRA_OUTPUT, uri)
            .addFlags(Intent.FLAG_GRANT_WRITE_URI_PERMISSION)
        intent.clipData = ClipData.newRawUri("photo", uri)
        pendingPhoto = Pair(result, file)
        try {
            startActivityForResult(intent, REQUEST_PHOTO)
        } catch (e: ActivityNotFoundException) {
            pendingPhoto = null
            result.error("camera", "This phone has no camera app", null)
        }
    }

    private fun onPhotoTaken(taken: Boolean) {
        val (result, file) = pendingPhoto ?: return
        pendingPhoto = null
        try {
            result.success(if (taken && file.length() > 0) file.readBytes() else null)
        } catch (e: IOException) {
            result.error("io", e.message, null)
        } finally {
            file.delete()
        }
    }

    /** Returns the name and the bytes of a file, or null if the user cancels. */
    private fun pickFile(maxSize: Int, result: MethodChannel.Result) {
        pendingFile?.first?.success(null)
        pendingFile = Pair(result, maxSize)
        val intent = Intent(Intent.ACTION_OPEN_DOCUMENT)
            .addCategory(Intent.CATEGORY_OPENABLE)
            .setType("*/*")
        startActivityForResult(intent, REQUEST_FILE)
    }

    private fun onFilePicked(uri: Uri?) {
        val (result, maxSize) = pendingFile ?: return
        pendingFile = null
        if (uri == null) {
            result.success(null)
            return
        }
        try {
            val stream = contentResolver.openInputStream(uri) ?: throw IOException("cannot open $uri")
            // One byte more than allowed tells that the file is too large.
            val bytes = stream.use { it.readAtMost(maxSize + 1) }
            if (bytes.size > maxSize) {
                result.error("size", "The file is larger than ${maxSize / 1024} KB", null)
                return
            }
            result.success(mapOf("name" to displayName(uri), "bytes" to bytes))
        } catch (e: IOException) {
            result.error("io", e.message, null)
        }
    }

    private fun InputStream.readAtMost(limit: Int): ByteArray {
        val output = ByteArrayOutputStream()
        val buffer = ByteArray(8192)
        while (output.size() < limit) {
            val count = read(buffer, 0, minOf(buffer.size, limit - output.size()))
            if (count < 0) break
            output.write(buffer, 0, count)
        }
        return output.toByteArray()
    }

    private fun displayName(uri: Uri): String {
        val columns = arrayOf(OpenableColumns.DISPLAY_NAME)
        contentResolver.query(uri, columns, null, null, null)?.use {
            if (it.moveToFirst() && !it.isNull(0)) return it.getString(0)
        }
        return uri.lastPathSegment ?: "file"
    }

    private fun saveFile(name: String, bytes: ByteArray, result: MethodChannel.Result) {
        pendingSave?.first?.success(false)
        pendingSave = Pair(result, bytes)
        val intent = Intent(Intent.ACTION_CREATE_DOCUMENT)
            .addCategory(Intent.CATEGORY_OPENABLE)
            .setType(FILE_TYPE)
            .putExtra(Intent.EXTRA_TITLE, name)
        startActivityForResult(intent, REQUEST_SAVE)
    }

    override fun onActivityResult(requestCode: Int, resultCode: Int, data: Intent?) {
        super.onActivityResult(requestCode, resultCode, data)
        if (requestCode == REQUEST_PICTURE) {
            onPicturePicked(if (resultCode == RESULT_OK) data?.data else null)
        }
        if (requestCode == REQUEST_PHOTO) onPhotoTaken(resultCode == RESULT_OK)
        if (requestCode == REQUEST_FILE) {
            onFilePicked(if (resultCode == RESULT_OK) data?.data else null)
        }
        if (requestCode != REQUEST_SAVE) return
        val (result, bytes) = pendingSave ?: return
        pendingSave = null
        val uri = if (resultCode == RESULT_OK) data?.data else null
        if (uri == null) {
            result.success(false)
            return
        }
        try {
            val out = contentResolver.openOutputStream(uri, "wt") ?: throw IOException("cannot open $uri")
            out.use { it.write(bytes) }
            result.success(true)
        } catch (e: IOException) {
            result.error("io", e.message, null)
        }
    }

    private fun shareFile(name: String, bytes: ByteArray, type: String, result: MethodChannel.Result) {
        val file = File(cacheDir, "share").apply { mkdirs() }.resolve(name)
        file.writeBytes(bytes)
        val uri = FileProvider.getUriForFile(this, "$packageName.files", file)
        val send = Intent(Intent.ACTION_SEND)
            .setType(type)
            .putExtra(Intent.EXTRA_STREAM, uri)
            .addFlags(Intent.FLAG_GRANT_READ_URI_PERMISSION)
        send.clipData = ClipData.newRawUri(name, uri)
        startActivity(Intent.createChooser(send, name))
        result.success(null)
    }

    private fun savePicture(name: String, png: ByteArray) {
        if (Build.VERSION.SDK_INT < Build.VERSION_CODES.Q) {
            // Writing to the shared folder would need another permission here
            File(getExternalFilesDir(Environment.DIRECTORY_PICTURES), name).writeBytes(png)
            return
        }
        val values = ContentValues().apply {
            put(MediaStore.Images.Media.DISPLAY_NAME, name)
            put(MediaStore.Images.Media.MIME_TYPE, "image/png")
            put(MediaStore.Images.Media.RELATIVE_PATH, "${Environment.DIRECTORY_PICTURES}/SignalQuest")
        }
        val uri = contentResolver.insert(MediaStore.Images.Media.EXTERNAL_CONTENT_URI, values)
            ?: throw IOException("the gallery refused the picture")
        val out = contentResolver.openOutputStream(uri) ?: throw IOException("cannot open $uri")
        out.use { it.write(png) }
    }

    private val audioManager get() = getSystemService(AudioManager::class.java)

    private fun audioDevices(): List<Map<String, Any>> =
        audioManager.getDevices(AudioManager.GET_DEVICES_ALL).mapNotNull { d ->
            val port = when (d.type) {
                AudioDeviceInfo.TYPE_BUILTIN_MIC, AudioDeviceInfo.TYPE_BUILTIN_SPEAKER -> "phone"
                // A USB-C adapter without its own sound chip also counts as the jack
                AudioDeviceInfo.TYPE_WIRED_HEADSET, AudioDeviceInfo.TYPE_WIRED_HEADPHONES,
                AudioDeviceInfo.TYPE_LINE_ANALOG -> "jack"
                AudioDeviceInfo.TYPE_USB_DEVICE, AudioDeviceInfo.TYPE_USB_HEADSET -> "usb"
                else -> return@mapNotNull null
            }
            val name = when (port) {
                "phone" -> if (d.isSource) "the phone's microphone" else "the phone's speaker"
                "jack" -> "the headphone jack"
                else -> d.productName.toString()
            }
            mapOf("id" to d.id, "port" to port, "name" to name, "input" to d.isSource)
        }

    private companion object {
        const val REQUEST_MIC = 1
        const val REQUEST_SAVE = 2
        const val REQUEST_LOCATION = 3
        const val REQUEST_PICTURE = 4
        const val REQUEST_FILE = 5
        const val REQUEST_PHOTO = 6
        const val REQUEST_NOTIFICATIONS = 7
        const val FILE_TYPE = "application/octet-stream"
    }
}
