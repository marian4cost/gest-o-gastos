package com.marianacosta.gastos

import android.app.Activity
import android.content.Intent
import android.net.Uri
import android.os.Handler
import android.os.Looper
import io.flutter.plugin.common.BinaryMessenger
import io.flutter.plugin.common.MethodChannel

/**
 * Local document-provider bridge for explicit JSON backup and restore.
 *
 * Register this beside the XLSX document channel in MainActivity. Forward
 * onActivityResult to this instance and return its Boolean result.
 */
class LocalBackup(private val activity: Activity) {
    private var pending: PendingOperation? = null
    private val mainHandler = Handler(Looper.getMainLooper())

    fun register(messenger: BinaryMessenger) {
        MethodChannel(messenger, CHANNEL).setMethodCallHandler { call, result ->
            when (call.method) {
                "exportLedger" -> {
                    val json = call.arguments as? String
                    if (json.isNullOrBlank()) {
                        result.error("invalid", "A cópia está vazia.", null)
                    } else {
                        launch(
                            result,
                            REQUEST_EXPORT,
                            Intent(Intent.ACTION_CREATE_DOCUMENT).apply {
                                addCategory(Intent.CATEGORY_OPENABLE)
                                type = MIME_JSON
                                putExtra(Intent.EXTRA_TITLE, BACKUP_NAME)
                                putExtra(Intent.EXTRA_LOCAL_ONLY, true)
                            },
                            json,
                        )
                    }
                }
                "importLedger" -> launch(
                    result,
                    REQUEST_IMPORT,
                    Intent(Intent.ACTION_OPEN_DOCUMENT).apply {
                        addCategory(Intent.CATEGORY_OPENABLE)
                        type = MIME_JSON
                        putExtra(Intent.EXTRA_MIME_TYPES, arrayOf(MIME_JSON, MIME_TEXT))
                        putExtra(Intent.EXTRA_LOCAL_ONLY, true)
                    },
                )
                else -> result.notImplemented()
            }
        }
    }

    private fun launch(
        result: MethodChannel.Result,
        requestCode: Int,
        intent: Intent,
        json: String? = null,
    ) {
        if (pending != null) {
            result.error("busy", "Já há uma cópia em seleção.", null)
            return
        }
        pending = PendingOperation(result, requestCode, json)
        try {
            @Suppress("DEPRECATION")
            activity.startActivityForResult(intent, requestCode)
        } catch (_: Exception) {
            pending = null
            result.error("picker", "O seletor de arquivos locais não pôde ser aberto.", null)
        }
    }

    fun onActivityResult(requestCode: Int, resultCode: Int, data: Intent?): Boolean {
        val operation = pending ?: return false
        if (requestCode != operation.requestCode) return false
        val uri = data?.data
        if (resultCode != Activity.RESULT_OK || uri == null) {
            pending = null
            operation.result.success(if (operation.requestCode == REQUEST_EXPORT) false else null)
            return true
        }

        pending = null
        Thread {
            try {
                if (operation.requestCode == REQUEST_EXPORT) {
                    write(uri, operation.json ?: error("Cópia vazia"))
                    mainHandler.post { operation.result.success(true) }
                } else {
                    val json = read(uri)
                    mainHandler.post { operation.result.success(json) }
                }
            } catch (_: Exception) {
                mainHandler.post {
                    if (operation.requestCode == REQUEST_EXPORT) {
                        operation.result.error(
                            "write",
                            "Não foi possível salvar a cópia escolhida.",
                            null,
                        )
                    } else {
                        operation.result.error(
                            "read",
                            "Não foi possível ler a cópia escolhida.",
                            null,
                        )
                    }
                }
            }
        }.start()
        return true
    }

    private fun write(uri: Uri, json: String) {
        val bytes = json.toByteArray(Charsets.UTF_8)
        require(bytes.size <= MAX_BACKUP_SIZE)
        val stream = activity.contentResolver.openOutputStream(uri, "wt")
            ?: error("Destino indisponível")
        stream.use { output ->
            output.write(bytes)
            output.flush()
        }
    }

    private fun read(uri: Uri): String {
        val input = activity.contentResolver.openInputStream(uri)
            ?: error("Arquivo indisponível")
        val bytes = input.use { source ->
            val output = java.io.ByteArrayOutputStream()
            val buffer = ByteArray(8192)
            while (true) {
                val count = source.read(buffer)
                if (count == -1) break
                require(output.size() + count <= MAX_BACKUP_SIZE)
                output.write(buffer, 0, count)
            }
            output.toByteArray()
        }
        return bytes.toString(Charsets.UTF_8)
    }

    private data class PendingOperation(
        val result: MethodChannel.Result,
        val requestCode: Int,
        val json: String?,
    )

    companion object {
        private const val CHANNEL = "gastos/backup"
        private const val MIME_JSON = "application/json"
        private const val MIME_TEXT = "text/plain"
        private const val BACKUP_NAME = "gestao-gastos-backup.json"
        private const val REQUEST_EXPORT = 41
        private const val REQUEST_IMPORT = 42
        private const val MAX_BACKUP_SIZE = 10 * 1024 * 1024
    }
}
