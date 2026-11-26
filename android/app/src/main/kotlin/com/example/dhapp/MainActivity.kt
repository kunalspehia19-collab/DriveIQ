package com.example.dhapp

import android.Manifest
import android.app.Activity
import android.bluetooth.BluetoothAdapter
import android.bluetooth.BluetoothManager
import android.bluetooth.BluetoothProfile
import android.content.ComponentName
import android.content.ContentValues
import android.content.Context
import android.content.Intent
import android.content.pm.PackageManager
import android.media.AudioDeviceInfo
import android.media.AudioManager
import android.media.MediaMetadata
import android.media.MediaScannerConnection
import android.media.session.MediaController
import android.media.session.MediaSessionManager
import android.media.session.PlaybackState
import android.net.Uri
import android.os.Build
import android.os.Environment
import android.os.Handler
import android.os.Looper
import android.os.SystemClock
import android.os.storage.StorageManager
import android.provider.DocumentsContract
import android.provider.MediaStore
import android.provider.Settings
import android.telecom.TelecomManager
import android.telephony.TelephonyManager
import android.view.KeyEvent
import androidx.annotation.NonNull
import androidx.core.content.ContextCompat
import androidx.core.content.FileProvider
import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel
import java.io.File
import java.io.FileOutputStream

class MainActivity : FlutterActivity() {
    private val CALLS_CHANNEL = "com.driveiq.app/calls"
    private val MEDIA_CHANNEL = "com.driveiq.app/media"
    private val STORAGE_CHANNEL = "com.driveiq.app/storage"
    private val STORAGE_TREE_PICKER_REQUEST_CODE = 4201

    private var pendingStoragePickerResult: MethodChannel.Result? = null

    override fun configureFlutterEngine(@NonNull flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)

        // Calls Channel Handler
        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, CALLS_CHANNEL).setMethodCallHandler { call, result ->
            when (call.method) {
                "endIncomingCall" -> {
                    val ended = endIncomingCall()
                    result.success(ended)
                }
                "isBluetoothConnected" -> {
                    val audioManager = getSystemService(Context.AUDIO_SERVICE) as? AudioManager
                    result.success(audioManager != null && isBluetoothAudioConnected(audioManager))
                }
                "autoAnswerAndRouteAudio" -> {
                    val route = answerCallAndRouteAudio()
                    result.success(route)
                }
                "autoAnswerAndSpeaker" -> {
                    val route = answerCallAndRouteAudio()
                    result.success(route != "failed")
                }
                "resetAudioRouting" -> {
                    resetCallAudioRouting()
                    result.success(true)
                }
                else -> result.notImplemented()
            }
        }

        // Media Control Channel Handler
        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, MEDIA_CHANNEL).setMethodCallHandler { call, result ->
            when (call.method) {
                "pause" -> {
                    val success = controlMedia("pause")
                    result.success(success)
                }
                "play" -> {
                    val success = controlMedia("play")
                    result.success(success)
                }
                "next" -> {
                    val success = controlMedia("next")
                    result.success(success)
                }
                "previous" -> {
                    val success = controlMedia("previous")
                    result.success(success)
                }
                "stop" -> {
                    val success = controlMedia("stop")
                    result.success(success)
                }
                "isNotificationAccessGranted" -> {
                    result.success(isNotificationAccessGranted())
                }
                "openNotificationAccessSettings" -> {
                    openNotificationAccessSettings()
                    result.success(true)
                }
                "getCurrentTrackInfo" -> {
                    result.success(getCurrentTrackInfo())
                }
                else -> result.notImplemented()
            }
        }

        // Visible Storage & SD Card SAF Channel Handler
        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, STORAGE_CHANNEL).setMethodCallHandler { call, result ->
            when (call.method) {
                "getStorageVolumes" -> {
                    result.success(getStorageVolumes())
                }
                "ensureInternalDriveIQFolder" -> {
                    result.success(ensureInternalDriveIQFolder())
                }
                "pickStorageDirectory" -> {
                    val preferSdCard = call.argument<Boolean>("preferSdCard") ?: false
                    launchStorageDirectoryPicker(preferSdCard, result)
                }
                "saveFileToStorage" -> {
                    val fileName = call.argument<String>("fileName") ?: "driveiq_file.bin"
                    val bytes = call.argument<ByteArray>("bytes") ?: ByteArray(0)
                    val mimeType = call.argument<String>("mimeType") ?: "application/octet-stream"
                    val treeUri = call.argument<String>("treeUri") ?: ""
                    result.success(saveFileToStorage(fileName, bytes, mimeType, treeUri))
                }
                "readFileBytes" -> {
                    val uriOrPath = call.argument<String>("uriOrPath") ?: ""
                    result.success(readFileBytes(uriOrPath))
                }
                "openPdfExternally" -> {
                    val uriOrPath = call.argument<String>("uriOrPath") ?: ""
                    result.success(openPdfExternally(uriOrPath))
                }
                else -> result.notImplemented()
            }
        }
    }

    private fun controlMedia(action: String): Boolean {
        var handled = false

        // 1. Direct control of active media players (YouTube Music, Spotify, local players) via MediaSessionManager
        try {
            val componentName = ComponentName(this, MediaNotificationListener::class.java)
            val mediaSessionManager = getSystemService(Context.MEDIA_SESSION_SERVICE) as? MediaSessionManager
            val controllers = mediaSessionManager?.getActiveSessions(componentName)

            if (!controllers.isNullOrEmpty()) {
                for (controller in controllers) {
                    try {
                        when (action) {
                            "pause" -> {
                                controller.transportControls.pause()
                                handled = true
                            }
                            "play" -> {
                                controller.transportControls.play()
                                handled = true
                            }
                            "next" -> {
                                controller.transportControls.skipToNext()
                                handled = true
                            }
                            "previous" -> {
                                controller.transportControls.skipToPrevious()
                                handled = true
                            }
                            "stop" -> {
                                controller.transportControls.stop()
                                handled = true
                            }
                        }
                    } catch (e: Exception) {
                        e.printStackTrace()
                    }
                }
            }
        } catch (e: Exception) {
            e.printStackTrace()
        }

        // 2. Hardware media key fallback (reinforces command through AudioManager and system broadcast)
        dispatchMediaKeyFallback(action)

        return true
    }

    private fun dispatchMediaKeyFallback(action: String) {
        val audioManager = getSystemService(Context.AUDIO_SERVICE) as? AudioManager ?: return
        val keyCode = when (action) {
            "pause" -> KeyEvent.KEYCODE_MEDIA_PAUSE
            "play" -> KeyEvent.KEYCODE_MEDIA_PLAY
            "next" -> KeyEvent.KEYCODE_MEDIA_NEXT
            "previous" -> KeyEvent.KEYCODE_MEDIA_PREVIOUS
            "stop" -> KeyEvent.KEYCODE_MEDIA_STOP
            else -> KeyEvent.KEYCODE_MEDIA_PLAY_PAUSE
        }

        val eventTime = SystemClock.uptimeMillis()
        val downEvent = KeyEvent(eventTime, eventTime, KeyEvent.ACTION_DOWN, keyCode, 0)
        val upEvent = KeyEvent(eventTime, eventTime, KeyEvent.ACTION_UP, keyCode, 0)

        try {
            audioManager.dispatchMediaKeyEvent(downEvent)
            audioManager.dispatchMediaKeyEvent(upEvent)
        } catch (e: Exception) {
            e.printStackTrace()
        }

        try {
            val downIntent = Intent(Intent.ACTION_MEDIA_BUTTON).apply {
                putExtra(Intent.EXTRA_KEY_EVENT, downEvent)
            }
            sendOrderedBroadcast(downIntent, null)

            val upIntent = Intent(Intent.ACTION_MEDIA_BUTTON).apply {
                putExtra(Intent.EXTRA_KEY_EVENT, upEvent)
            }
            sendOrderedBroadcast(upIntent, null)
        } catch (e: Exception) {
            e.printStackTrace()
        }
    }

    private fun getCurrentTrackInfo(): Map<String, Any?> {
        try {
            val componentName = ComponentName(this, MediaNotificationListener::class.java)
            val mediaSessionManager = getSystemService(Context.MEDIA_SESSION_SERVICE) as? MediaSessionManager
            val controllers = mediaSessionManager?.getActiveSessions(componentName)

            if (!controllers.isNullOrEmpty()) {
                for (controller in controllers) {
                    val state = controller.playbackState?.state
                    val isPlaying = state == PlaybackState.STATE_PLAYING
                    val metadata = controller.metadata
                    val title = metadata?.getString(MediaMetadata.METADATA_KEY_TITLE)
                    val artist = metadata?.getString(MediaMetadata.METADATA_KEY_ARTIST)
                    val album = metadata?.getString(MediaMetadata.METADATA_KEY_ALBUM)
                    return mapOf(
                        "hasActiveSession" to true,
                        "isPlaying" to isPlaying,
                        "title" to (title ?: "Unknown Title"),
                        "artist" to (artist ?: "Unknown Artist"),
                        "album" to (album ?: ""),
                        "packageName" to (controller.packageName ?: "")
                    )
                }
            }
        } catch (e: Exception) {
            e.printStackTrace()
        }
        return mapOf("hasActiveSession" to false, "isPlaying" to false)
    }

    private fun isNotificationAccessGranted(): Boolean {
        return try {
            val flat = Settings.Secure.getString(contentResolver, "enabled_notification_listeners")
            flat != null && flat.contains(packageName)
        } catch (e: Exception) {
            false
        }
    }

    private fun openNotificationAccessSettings() {
        try {
            val intent = Intent(Settings.ACTION_NOTIFICATION_LISTENER_SETTINGS).apply {
                addFlags(Intent.FLAG_ACTIVITY_NEW_TASK)
            }
            startActivity(intent)
        } catch (e: Exception) {
            e.printStackTrace()
        }
    }

    private fun endIncomingCall(): Boolean {
        return try {
            if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.P) {
                val telecomManager = getSystemService(Context.TELECOM_SERVICE) as? TelecomManager
                @Suppress("DEPRECATION")
                val ended = telecomManager?.endCall() ?: false
                if (ended) return true
            }

            // Reflection fallback for Android 7-8 (API 24-27)
            val telephonyManager = getSystemService(Context.TELEPHONY_SERVICE) as? TelephonyManager
            if (telephonyManager != null) {
                val clazz = Class.forName(telephonyManager.javaClass.name)
                val getITelephony = clazz.getDeclaredMethod("getITelephony")
                getITelephony.isAccessible = true
                val telephonyService = getITelephony.invoke(telephonyManager)
                val endCallMethod = telephonyService.javaClass.getDeclaredMethod("endCall")
                endCallMethod.invoke(telephonyService)
                return true
            }
            false
        } catch (e: Exception) {
            e.printStackTrace()
            false
        }
    }

    private fun isBluetoothAudioConnected(audioManager: AudioManager): Boolean {
        try {
            val outputDevices = audioManager.getDevices(AudioManager.GET_DEVICES_OUTPUTS)
            for (device in outputDevices) {
                val type = device.type
                if (type == AudioDeviceInfo.TYPE_BLUETOOTH_SCO ||
                    type == AudioDeviceInfo.TYPE_BLUETOOTH_A2DP ||
                    (Build.VERSION.SDK_INT >= Build.VERSION_CODES.S &&
                        (type == AudioDeviceInfo.TYPE_BLE_HEADSET ||
                            type == AudioDeviceInfo.TYPE_BLE_SPEAKER ||
                            type == AudioDeviceInfo.TYPE_HEARING_AID))
                ) {
                    return true
                }
            }

            if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.S) {
                for (device in audioManager.availableCommunicationDevices) {
                    val type = device.type
                    if (type == AudioDeviceInfo.TYPE_BLUETOOTH_SCO ||
                        type == AudioDeviceInfo.TYPE_BLE_HEADSET ||
                        type == AudioDeviceInfo.TYPE_HEARING_AID
                    ) {
                        return true
                    }
                }
            }

            val canQueryBtAdapter = Build.VERSION.SDK_INT < Build.VERSION_CODES.S ||
                ContextCompat.checkSelfPermission(this, Manifest.permission.BLUETOOTH_CONNECT) ==
                PackageManager.PERMISSION_GRANTED
            if (canQueryBtAdapter) {
                val btManager = getSystemService(Context.BLUETOOTH_SERVICE) as? BluetoothManager
                val adapter: BluetoothAdapter? = btManager?.adapter
                if (adapter != null && adapter.isEnabled) {
                    val headsetConnected =
                        adapter.getProfileConnectionState(BluetoothProfile.HEADSET) ==
                            BluetoothProfile.STATE_CONNECTED
                    val a2dpConnected =
                        adapter.getProfileConnectionState(BluetoothProfile.A2DP) ==
                            BluetoothProfile.STATE_CONNECTED
                    if (headsetConnected || a2dpConnected) {
                        return true
                    }
                }
            }

            @Suppress("DEPRECATION")
            if (audioManager.isBluetoothScoOn || audioManager.isBluetoothA2dpOn) {
                return true
            }
        } catch (e: Exception) {
            e.printStackTrace()
        }
        return false
    }

    private fun applyCallAudioRouting(audioManager: AudioManager): String {
        return try {
            val btConnected = isBluetoothAudioConnected(audioManager)
            if (btConnected) {
                // Bluetooth is connected -> transfer call audio directly to Bluetooth (never speaker)
                @Suppress("DEPRECATION")
                audioManager.isSpeakerphoneOn = false

                var routedViaCommDevice = false
                if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.S) {
                    val btDevice = audioManager.availableCommunicationDevices.firstOrNull {
                        it.type == AudioDeviceInfo.TYPE_BLUETOOTH_SCO ||
                            it.type == AudioDeviceInfo.TYPE_BLE_HEADSET ||
                            it.type == AudioDeviceInfo.TYPE_HEARING_AID
                    }
                    if (btDevice != null) {
                        routedViaCommDevice = audioManager.setCommunicationDevice(btDevice)
                    }
                }

                if (!routedViaCommDevice) {
                    @Suppress("DEPRECATION")
                    run {
                        audioManager.isBluetoothScoOn = true
                        try {
                            audioManager.startBluetoothSco()
                        } catch (_: Exception) {}
                    }
                }
                "bluetooth"
            } else {
                // No Bluetooth -> turn phone speaker ON
                if (audioManager.mode == AudioManager.MODE_NORMAL) {
                    audioManager.mode = AudioManager.MODE_IN_CALL
                }

                if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.S) {
                    val speakerDevice = audioManager.availableCommunicationDevices.firstOrNull {
                        it.type == AudioDeviceInfo.TYPE_BUILTIN_SPEAKER
                    }
                    if (speakerDevice != null) {
                        audioManager.setCommunicationDevice(speakerDevice)
                    }
                }

                @Suppress("DEPRECATION")
                run {
                    audioManager.isBluetoothScoOn = false
                    audioManager.isSpeakerphoneOn = true
                }
                "speaker"
            }
        } catch (e: Exception) {
            e.printStackTrace()
            "failed"
        }
    }

    private fun answerCallAndRouteAudio(): String {
        return try {
            val telecomManager = getSystemService(Context.TELECOM_SERVICE) as? TelecomManager
            val audioManager = getSystemService(Context.AUDIO_SERVICE) as? AudioManager
                ?: return "failed"

            val expectedRoute = if (isBluetoothAudioConnected(audioManager)) "bluetooth" else "speaker"

            // 1. Accept the incoming call
            if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) {
                @Suppress("DEPRECATION")
                telecomManager?.acceptRingingCall()
            } else {
                val eventTime = SystemClock.uptimeMillis()
                val down = Intent(Intent.ACTION_MEDIA_BUTTON).apply {
                    putExtra(
                        Intent.EXTRA_KEY_EVENT,
                        KeyEvent(eventTime, eventTime, KeyEvent.ACTION_DOWN, KeyEvent.KEYCODE_HEADSETHOOK, 0)
                    )
                }
                val up = Intent(Intent.ACTION_MEDIA_BUTTON).apply {
                    putExtra(
                        Intent.EXTRA_KEY_EVENT,
                        KeyEvent(eventTime, eventTime, KeyEvent.ACTION_UP, KeyEvent.KEYCODE_HEADSETHOOK, 0)
                    )
                }
                sendOrderedBroadcast(down, null)
                sendOrderedBroadcast(up, null)
            }

            // 2. Apply and reinforce audio routing after call transitions to IN_CALL
            val mainHandler = Handler(Looper.getMainLooper())
            for (delayMs in longArrayOf(700L, 1500L, 2600L)) {
                mainHandler.postDelayed({
                    applyCallAudioRouting(audioManager)
                }, delayMs)
            }

            expectedRoute
        } catch (e: Exception) {
            e.printStackTrace()
            "failed"
        }
    }

    private fun resetCallAudioRouting() {
        try {
            val audioManager = getSystemService(Context.AUDIO_SERVICE) as? AudioManager ?: return
            if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.S) {
                audioManager.clearCommunicationDevice()
            }
            @Suppress("DEPRECATION")
            run {
                audioManager.isSpeakerphoneOn = false
                audioManager.isBluetoothScoOn = false
                try {
                    audioManager.stopBluetoothSco()
                } catch (_: Exception) {}
            }
            audioManager.mode = AudioManager.MODE_NORMAL
        } catch (e: Exception) {
            e.printStackTrace()
        }
    }

    private fun getStorageVolumes(): Map<String, Any?> {
        var hasSdCard = false
        var sdCardLabel: String? = null
        try {
            val storageManager = getSystemService(Context.STORAGE_SERVICE) as? StorageManager
            if (storageManager != null && Build.VERSION.SDK_INT >= Build.VERSION_CODES.N) {
                for (vol in storageManager.storageVolumes) {
                    if (vol.isRemovable) {
                        hasSdCard = true
                        sdCardLabel = vol.getDescription(this)
                        break
                    }
                }
            }
        } catch (e: Exception) {
            e.printStackTrace()
        }

        val downloadsDir = Environment.getExternalStoragePublicDirectory(Environment.DIRECTORY_DOWNLOADS)
        val internalDriveIq = File(downloadsDir, "DriveIQ").absolutePath

        return mapOf(
            "internalFolderPath" to internalDriveIq,
            "hasSdCard" to hasSdCard,
            "sdCardLabel" to sdCardLabel
        )
    }

    private fun ensureInternalDriveIQFolder(): Map<String, Any?> {
        val downloadsDir = Environment.getExternalStoragePublicDirectory(Environment.DIRECTORY_DOWNLOADS)
        val driveIqDir = File(downloadsDir, "DriveIQ")
        try {
            if (!driveIqDir.exists()) {
                driveIqDir.mkdirs()
            }
        } catch (_: Exception) {}

        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.Q) {
            try {
                val relativePath = "${Environment.DIRECTORY_DOWNLOADS}/DriveIQ/"
                val projection = arrayOf(MediaStore.Downloads._ID)
                val selection = "${MediaStore.Downloads.RELATIVE_PATH} LIKE ?"
                val cursor = contentResolver.query(
                    MediaStore.Downloads.EXTERNAL_CONTENT_URI,
                    projection,
                    selection,
                    arrayOf("%DriveIQ%"),
                    null
                )
                val hasAnyFile = cursor?.use { it.count > 0 } ?: false
                if (!hasAnyFile) {
                    val values = ContentValues().apply {
                        put(MediaStore.Downloads.DISPLAY_NAME, "DriveIQ_Backups_Info.txt")
                        put(MediaStore.Downloads.MIME_TYPE, "text/plain")
                        put(MediaStore.Downloads.RELATIVE_PATH, relativePath)
                        put(MediaStore.Downloads.IS_PENDING, 1)
                    }
                    val uri = contentResolver.insert(MediaStore.Downloads.EXTERNAL_CONTENT_URI, values)
                    if (uri != null) {
                        contentResolver.openOutputStream(uri)?.use { out ->
                            out.write("DriveIQ encrypted backups and PDF reports are stored in this folder.\n".toByteArray())
                        }
                        values.clear()
                        values.put(MediaStore.Downloads.IS_PENDING, 0)
                        contentResolver.update(uri, values, null, null)
                    }
                }
            } catch (e: Exception) {
                e.printStackTrace()
            }
        } else {
            try {
                val infoFile = File(driveIqDir, "DriveIQ_Backups_Info.txt")
                if (!infoFile.exists()) {
                    infoFile.writeText("DriveIQ encrypted backups and PDF reports are stored in this folder.\n")
                    MediaScannerConnection.scanFile(this, arrayOf(infoFile.absolutePath), null, null)
                }
            } catch (e: Exception) {
                e.printStackTrace()
            }
        }

        return mapOf(
            "success" to true,
            "path" to driveIqDir.absolutePath,
            "displayPath" to "Internal Storage / Download / DriveIQ"
        )
    }

    private fun launchStorageDirectoryPicker(preferSdCard: Boolean, result: MethodChannel.Result) {
        if (pendingStoragePickerResult != null) {
            pendingStoragePickerResult?.success(null)
            pendingStoragePickerResult = null
        }
        pendingStoragePickerResult = result

        try {
            var intent: Intent? = null
            if (preferSdCard && Build.VERSION.SDK_INT >= Build.VERSION_CODES.Q) {
                val storageManager = getSystemService(Context.STORAGE_SERVICE) as? StorageManager
                val removable = storageManager?.storageVolumes?.firstOrNull { it.isRemovable }
                if (removable != null) {
                    intent = removable.createOpenDocumentTreeIntent()
                }
            }
            if (intent == null) {
                intent = Intent(Intent.ACTION_OPEN_DOCUMENT_TREE).apply {
                    putExtra("android.provider.extra.SHOW_ADVANCED", true)
                }
            }
            intent.addFlags(
                Intent.FLAG_GRANT_READ_URI_PERMISSION or
                    Intent.FLAG_GRANT_WRITE_URI_PERMISSION or
                    Intent.FLAG_GRANT_PERSISTABLE_URI_PERMISSION or
                    Intent.FLAG_GRANT_PREFIX_URI_PERMISSION
            )
            startActivityForResult(intent, STORAGE_TREE_PICKER_REQUEST_CODE)
        } catch (e: Exception) {
            e.printStackTrace()
            pendingStoragePickerResult?.error("PICKER_ERROR", e.message, null)
            pendingStoragePickerResult = null
        }
    }

    @Deprecated("Deprecated in Java")
    override fun onActivityResult(requestCode: Int, resultCode: Int, data: Intent?) {
        if (requestCode == STORAGE_TREE_PICKER_REQUEST_CODE) {
            val callback = pendingStoragePickerResult
            pendingStoragePickerResult = null

            if (resultCode == Activity.RESULT_OK && data?.data != null) {
                val treeUri = data.data!!
                try {
                    val takeFlags =
                        Intent.FLAG_GRANT_READ_URI_PERMISSION or Intent.FLAG_GRANT_WRITE_URI_PERMISSION
                    contentResolver.takePersistableUriPermission(treeUri, takeFlags)
                } catch (_: Exception) {}

                val docId = try {
                    DocumentsContract.getTreeDocumentId(treeUri)
                } catch (_: Exception) {
                    ""
                }

                val volumeType: String
                val displayPath: String
                if (docId.startsWith("primary:")) {
                    volumeType = "internal"
                    val sub = docId.removePrefix("primary:").trim('/')
                    displayPath = if (sub.isEmpty()) {
                        "Internal Storage"
                    } else {
                        "Internal Storage / ${sub.replace("/", " / ")}"
                    }
                } else if (docId.contains(":")) {
                    volumeType = "sdcard"
                    val parts = docId.split(":", limit = 2)
                    val sub = parts.getOrElse(1) { "" }.trim('/')
                    displayPath = if (sub.isEmpty()) {
                        "SD Card"
                    } else {
                        "SD Card / ${sub.replace("/", " / ")}"
                    }
                } else {
                    volumeType = "sdcard"
                    displayPath = "Custom Storage Folder"
                }

                callback?.success(
                    mapOf(
                        "uri" to treeUri.toString(),
                        "volumeType" to volumeType,
                        "displayPath" to displayPath
                    )
                )
            } else {
                callback?.success(null)
            }
            return
        }
        super.onActivityResult(requestCode, resultCode, data)
    }

    private fun saveFileToStorage(
        fileName: String,
        bytes: ByteArray,
        mimeType: String,
        treeUriString: String
    ): Map<String, Any?> {
        if (treeUriString.isNotEmpty()) {
            try {
                val treeUri = Uri.parse(treeUriString)
                val treeDocId = DocumentsContract.getTreeDocumentId(treeUri)
                val parentDocUri = DocumentsContract.buildDocumentUriUsingTree(treeUri, treeDocId)
                val childrenUri = DocumentsContract.buildChildDocumentsUriUsingTree(treeUri, treeDocId)

                // Replace existing file with the same name if present
                try {
                    contentResolver.query(
                        childrenUri,
                        arrayOf(
                            DocumentsContract.Document.COLUMN_DOCUMENT_ID,
                            DocumentsContract.Document.COLUMN_DISPLAY_NAME
                        ),
                        null,
                        null,
                        null
                    )?.use { cursor ->
                        while (cursor.moveToNext()) {
                            val name = cursor.getString(1)
                            if (name == fileName) {
                                val existingId = cursor.getString(0)
                                val existingUri = DocumentsContract.buildDocumentUriUsingTree(treeUri, existingId)
                                DocumentsContract.deleteDocument(contentResolver, existingUri)
                                break
                            }
                        }
                    }
                } catch (_: Exception) {}

                val docUri = DocumentsContract.createDocument(contentResolver, parentDocUri, mimeType, fileName)
                if (docUri != null) {
                    contentResolver.openOutputStream(docUri, "w")?.use { out ->
                        out.write(bytes)
                        out.flush()
                    }
                    return mapOf(
                        "success" to true,
                        "uri" to docUri.toString(),
                        "displayPath" to fileName
                    )
                }
            } catch (e: Exception) {
                e.printStackTrace()
            }
        }

        // Default: visible Internal Storage Download/DriveIQ folder
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.Q) {
            try {
                val relativePath = "${Environment.DIRECTORY_DOWNLOADS}/DriveIQ/"
                // Delete existing entry with exact same display name inside Download/DriveIQ
                try {
                    contentResolver.delete(
                        MediaStore.Downloads.EXTERNAL_CONTENT_URI,
                        "${MediaStore.Downloads.DISPLAY_NAME} = ? AND ${MediaStore.Downloads.RELATIVE_PATH} LIKE ?",
                        arrayOf(fileName, "%DriveIQ%")
                    )
                } catch (_: Exception) {}

                val values = ContentValues().apply {
                    put(MediaStore.Downloads.DISPLAY_NAME, fileName)
                    put(MediaStore.Downloads.MIME_TYPE, mimeType)
                    put(MediaStore.Downloads.RELATIVE_PATH, relativePath)
                    put(MediaStore.Downloads.IS_PENDING, 1)
                }
                val uri = contentResolver.insert(MediaStore.Downloads.EXTERNAL_CONTENT_URI, values)
                if (uri != null) {
                    contentResolver.openOutputStream(uri, "w")?.use { out ->
                        out.write(bytes)
                        out.flush()
                    }
                    values.clear()
                    values.put(MediaStore.Downloads.IS_PENDING, 0)
                    contentResolver.update(uri, values, null, null)

                    val visiblePath = File(
                        Environment.getExternalStoragePublicDirectory(Environment.DIRECTORY_DOWNLOADS),
                        "DriveIQ/$fileName"
                    ).absolutePath

                    return mapOf(
                        "success" to true,
                        "uri" to uri.toString(),
                        "path" to visiblePath,
                        "displayPath" to "Internal Storage / Download / DriveIQ / $fileName"
                    )
                }
            } catch (e: Exception) {
                e.printStackTrace()
            }
        }

        // Fallback for API < 29 or direct filesystem write
        return try {
            val downloadsDir = Environment.getExternalStoragePublicDirectory(Environment.DIRECTORY_DOWNLOADS)
            val driveIqDir = File(downloadsDir, "DriveIQ")
            if (!driveIqDir.exists()) {
                driveIqDir.mkdirs()
            }
            val file = File(driveIqDir, fileName)
            FileOutputStream(file).use { out ->
                out.write(bytes)
                out.flush()
            }
            MediaScannerConnection.scanFile(this, arrayOf(file.absolutePath), arrayOf(mimeType), null)
            mapOf(
                "success" to true,
                "uri" to Uri.fromFile(file).toString(),
                "path" to file.absolutePath,
                "displayPath" to "Internal Storage / Download / DriveIQ / $fileName"
            )
        } catch (e: Exception) {
            e.printStackTrace()
            mapOf("success" to false, "error" to e.message)
        }
    }

    private fun readFileBytes(uriOrPath: String): ByteArray? {
        return try {
            if (uriOrPath.startsWith("content://")) {
                contentResolver.openInputStream(Uri.parse(uriOrPath))?.use { it.readBytes() }
            } else {
                val cleanPath = uriOrPath.removePrefix("file://")
                val f = File(cleanPath)
                if (f.exists()) f.readBytes() else null
            }
        } catch (e: Exception) {
            e.printStackTrace()
            null
        }
    }

    private fun openPdfExternally(uriOrPath: String): Boolean {
        return try {
            val uri: Uri = if (uriOrPath.startsWith("content://")) {
                Uri.parse(uriOrPath)
            } else {
                val cleanPath = uriOrPath.removePrefix("file://")
                val file = File(cleanPath)
                FileProvider.getUriForFile(this, "$packageName.flutter.share_provider", file)
            }
            val intent = Intent(Intent.ACTION_VIEW).apply {
                setDataAndType(uri, "application/pdf")
                addFlags(Intent.FLAG_GRANT_READ_URI_PERMISSION or Intent.FLAG_ACTIVITY_NEW_TASK)
            }
            startActivity(Intent.createChooser(intent, "Open Encrypted PDF"))
            true
        } catch (e: Exception) {
            e.printStackTrace()
            false
        }
    }
}