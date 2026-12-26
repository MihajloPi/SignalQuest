// Copyright (C) 2026 MihajloPi and SignalQuest contributors
// SPDX-License-Identifier: GPL-3.0-or-later

package io.github.mihajlopi.signalquest

import android.Manifest
import android.content.ActivityNotFoundException
import android.content.ClipData
import android.content.ContentValues
import android.content.Intent
import android.content.pm.ActivityInfo
import android.content.pm.PackageManager
import android.content.res.Configuration
import android.graphics.Bitmap
import android.graphics.ColorSpace
import android.graphics.ImageDecoder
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
import java.nio.ByteBuffer
import kotlin.concurrent.thread
import kotlin.math.roundToInt

private const val TABLET_WIDTH_DP = 600
private const val MAX_PICTURE_SIDE = 1600

class MainActivity : FlutterActivity() {
    private var audioWatcher: AudioDeviceCallback? = null
    private var askedForNotifications = false
    private var pendingMicrophone: MethodChannel.Result? = null
    private var pendingAll: MethodChannel.Result? = null
    private var pendingReception: Pair<MethodChannel.Result, String>? = null
    private var pendingLocation: MethodChannel.Result? = null
    private var pendingPicture: MethodChannel.Result? = null
    private var pendingPhoto: Pair<MethodChannel.Result, File>? = null
    private var pendingFile: Pair<MethodChannel.Result, Int>? = null
    private var pendingSave: Pair<MethodChannel.Result, ByteArray>? = null

    /** Phones stay upright; tablets and unfolded phones may be turned. */
    private fun limitOrientation(config: Configuration) {
        requestedOrientation = if (config.smallestScreenWidthDp < TABLET_WIDTH_DP) {
            ActivityInfo.SCREEN_ORIENTATION_PORTRAIT
        } else {
            ActivityInfo.SCREEN_ORIENTATION_FULL_USER
        }
    }

    override fun onConfigurationChanged(newConfig: Configuration) {
        super.onConfigurationChanged(newConfig)
        limitOrientation(newConfig)
    }

    override fun onCreate(savedInstanceState: Bundle?) {
        limitOrientation(resources.configuration)
        super.onCreate(savedInstanceState)
        // Reception stops when the screen turns off, so keep it on
        window.addFlags(WindowManager.LayoutParams.FLAG_KEEP_SCREEN_ON)
    }

    override fun onStart() {
        super.onStart()
        StormNotice.isAppInUse = true
    }

    override fun onStop() {
        StormNotice.isAppInUse = false
        super.onStop()
    }

    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        val channel = MethodChannel(flutterEngine.dartExecutor.binaryMessenger, "io.github.mihajlopi.signalquest/platform")
        val watcher = object : AudioDeviceCallback() {
            override fun onAudioDevicesAdded(added: Array<out AudioDeviceInfo>) = changed()
            override fun onAudioDevicesRemoved(removed: Array<out AudioDeviceInfo>) = changed()
            private fun changed() = channel.invokeMethod("audioDevicesChanged", null)
        }
        audioManager.registerAudioDeviceCallback(watcher, null)
        audioWatcher = watcher
        ReceptionService.onStopped = { channel.invokeMethod("receptionStopped", null) }
        EventChannel(flutterEngine.dartExecutor.binaryMessenger, "io.github.mihajlopi.signalquest/position")
            .setStreamHandler(LocationSource(this))
        channel.setMethodCallHandler { call, result ->
                when (call.method) {
                    "requestPermissions" -> requestAllPermissions(result)
                    "requestMicrophone" -> requestMicrophone(result)
                    "requestLocation" -> requestLocation(result)
                    "openLocationSettings" -> {
                        startActivity(Intent(Settings.ACTION_LOCATION_SOURCE_SETTINGS))
                        result.success(null)
                    }
                    "appVersion" -> result.success(
                        packageManager.getPackageInfo(packageName, 0).versionName ?: "",
                    )
                    "openPage" -> result.success(openPage(call.arguments as String))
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
                    "watchStorms" -> {
                        val isOn = call.arguments as Boolean
                        StormJob.schedule(this, isOn)
                        val permission = Manifest.permission.POST_NOTIFICATIONS
                        if (
                            isOn && Build.VERSION.SDK_INT >= Build.VERSION_CODES.TIRAMISU &&
                                checkSelfPermission(permission) != PackageManager.PERMISSION_GRANTED
                        ) {
                            requestPermissions(arrayOf(permission), REQUEST_STORM)
                        }
                        result.success(null)
                    }
                    "notifyStorm" -> {
                        StormNotice.show(this, call.arguments())
                        result.success(null)
                    }
                    "takePicture" -> takePicture(result)
                    "pickFile" -> pickFile(call.argument("maxSize")!!, result)
                    "audioDevices" -> result.success(audioDevices())
                    "useBluetoothMicrophone" -> {
                        useBluetoothMicrophone(call.arguments as Boolean)
                        result.success(null)
                    }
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
        useBluetoothMicrophone(false)
        ReceptionService.onStopped = null
        super.cleanUpFlutterEngine(flutterEngine)
    }

    private fun openPage(url: String): Boolean =
        try {
            startActivity(Intent(Intent.ACTION_VIEW, android.net.Uri.parse(url)))
            true
        } catch (e: android.content.ActivityNotFoundException) {
            false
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

    /** Android shows one question after the other, and none for what is granted already. */
    private fun requestAllPermissions(result: MethodChannel.Result) {
        val wanted =
            buildList {
                add(Manifest.permission.RECORD_AUDIO)
                if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.TIRAMISU) {
                    add(Manifest.permission.POST_NOTIFICATIONS)
                }
                add(Manifest.permission.ACCESS_COARSE_LOCATION)
                add(Manifest.permission.ACCESS_FINE_LOCATION)
            }
        val missing = wanted.filter { checkSelfPermission(it) != PackageManager.PERMISSION_GRANTED }
        if (missing.isEmpty() || pendingAll != null) {
            result.success(null)
            return
        }
        pendingAll = result
        requestPermissions(missing.toTypedArray(), REQUEST_ALL)
    }

    override fun onRequestPermissionsResult(code: Int, permissions: Array<out String>, results: IntArray) {
        super.onRequestPermissionsResult(code, permissions, results)
        // The approximate location is enough for the network position
        val granted = results.any { it == PackageManager.PERMISSION_GRANTED }
        if (code == REQUEST_ALL) {
            pendingAll?.success(null)
            pendingAll = null
        }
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
        // Large photos take a second, which must not stop the screen.
        thread {
            try {
                val stream = contentResolver.openInputStream(uri) ?: throw IOException("cannot open $uri")
                // One byte more than allowed tells that the file is too large.
                val bytes = stream.use { it.readAtMost(maxSize + 1) }
                val tooLarge = bytes.size > maxSize
                val picture = decodePicture(uri)
                runOnUiThread {
                    if (tooLarge && picture == null) {
                        result.error("size", "The file is larger than ${maxSize / 1024} KB", null)
                    } else {
                        val file = mapOf("name" to displayName(uri), "bytes" to if (tooLarge) null else bytes)
                        result.success(file + (picture ?: emptyMap()))
                    }
                }
            } catch (e: IOException) {
                runOnUiThread { result.error("io", e.message, null) }
            }
        }
    }

    /**
     * Returns the upright RGBA pixels and the size of a picture in any format that Android reads,
     * at most [MAX_PICTURE_SIDE] wide and high. Returns null for other files.
     */
    private fun decodePicture(uri: Uri): Map<String, Any>? {
        val bitmap = try {
            ImageDecoder.decodeBitmap(ImageDecoder.createSource(contentResolver, uri)) { decoder, info, _ ->
                decoder.allocator = ImageDecoder.ALLOCATOR_SOFTWARE
                decoder.setTargetColorSpace(ColorSpace.get(ColorSpace.Named.SRGB))
                val side = maxOf(info.size.width, info.size.height)
                if (side > MAX_PICTURE_SIDE) {
                    val scale = MAX_PICTURE_SIDE.toDouble() / side
                    decoder.setTargetSize(
                        maxOf(1, (info.size.width * scale).roundToInt()),
                        maxOf(1, (info.size.height * scale).roundToInt()),
                    )
                }
            }
        } catch (e: IOException) {
            return null
        }
        // Some formats decode to more than 8 bits per colour.
        val plain = if (bitmap.config == Bitmap.Config.ARGB_8888) {
            bitmap
        } else {
            bitmap.copy(Bitmap.Config.ARGB_8888, false)
        }
        val pixels = ByteBuffer.allocate(plain.width * plain.height * 4)
        plain.copyPixelsToBuffer(pixels)
        return mapOf("pixels" to pixels.array(), "width" to plain.width, "height" to plain.height)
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

    /** The connection for calls carries the microphone of a Bluetooth headset. */
    private var usesBluetoothMicrophone = false

    /**
     * A headset is listed once for music and once for calls. Music sounds better, but stops while
     * the connection for calls is open.
     */
    private fun rank(d: AudioDeviceInfo): Int =
        if ((d.type == AudioDeviceInfo.TYPE_BLUETOOTH_SCO) == usesBluetoothMicrophone) 0 else 1

    @Suppress("DEPRECATION") // before Android 12
    private fun useBluetoothMicrophone(on: Boolean) {
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.S) {
            // Asked again whenever devices change, because the headset can connect later.
            val headset = if (!on) null else audioManager.availableCommunicationDevices.firstOrNull {
                it.type == AudioDeviceInfo.TYPE_BLUETOOTH_SCO ||
                    it.type == AudioDeviceInfo.TYPE_BLE_HEADSET
            }
            val current = audioManager.communicationDevice
            when {
                headset != null -> if (current?.id != headset.id) {
                    audioManager.setCommunicationDevice(headset)
                }
                usesBluetoothMicrophone -> audioManager.clearCommunicationDevice()
            }
            usesBluetoothMicrophone = headset != null
        } else if (on != usesBluetoothMicrophone) {
            if (on) audioManager.startBluetoothSco() else audioManager.stopBluetoothSco()
            audioManager.isBluetoothScoOn = on
            usesBluetoothMicrophone = on
        }
    }

    /** Without it, "unprocessed" is the normal microphone, with noise suppression. */
    private val unprocessed by lazy {
        audioManager.getProperty(AudioManager.PROPERTY_SUPPORT_AUDIO_SOURCE_UNPROCESSED) == "true"
    }

    private fun audioDevices(): List<Map<String, Any>> =
        audioManager.getDevices(AudioManager.GET_DEVICES_ALL).sortedBy(::rank).mapNotNull { d ->
            val port = when (d.type) {
                AudioDeviceInfo.TYPE_BUILTIN_MIC, AudioDeviceInfo.TYPE_BUILTIN_SPEAKER -> "phone"
                // A USB-C adapter without its own sound chip also counts as the jack
                AudioDeviceInfo.TYPE_WIRED_HEADSET, AudioDeviceInfo.TYPE_WIRED_HEADPHONES,
                AudioDeviceInfo.TYPE_LINE_ANALOG -> "jack"
                AudioDeviceInfo.TYPE_USB_DEVICE, AudioDeviceInfo.TYPE_USB_HEADSET -> "usb"
                AudioDeviceInfo.TYPE_BLUETOOTH_A2DP, AudioDeviceInfo.TYPE_BLUETOOTH_SCO,
                AudioDeviceInfo.TYPE_BLE_HEADSET, AudioDeviceInfo.TYPE_BLE_SPEAKER -> "bluetooth"
                else -> return@mapNotNull null
            }
            val name = when (port) {
                "phone" -> if (d.isSource) "the phone's microphone" else "the phone's speaker"
                "jack" -> "the headphone jack"
                else -> d.productName.toString()
            }
            mapOf(
                "id" to d.id, "port" to port, "name" to name, "input" to d.isSource,
                "manySpeakers" to (d.type == AudioDeviceInfo.TYPE_BUILTIN_SPEAKER &&
                    resources.configuration.smallestScreenWidthDp >= 600),
                "unprocessed" to (d.isSource && unprocessed),
            )
        }

    private companion object {
        const val REQUEST_MIC = 1
        const val REQUEST_SAVE = 2
        const val REQUEST_LOCATION = 3
        const val REQUEST_PICTURE = 4
        const val REQUEST_FILE = 5
        const val REQUEST_PHOTO = 6
        const val REQUEST_NOTIFICATIONS = 7
        const val REQUEST_STORM = 8
        const val REQUEST_ALL = 9
        const val FILE_TYPE = "application/octet-stream"
    }
}
