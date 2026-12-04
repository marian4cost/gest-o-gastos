package com.marianacosta.gastos

import android.app.Activity
import android.content.Intent
import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel
import java.io.ByteArrayOutputStream

class MainActivity : FlutterActivity() {
    private var pending: MethodChannel.Result? = null

    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, "gastos/documentos")
            .setMethodCallHandler { call, result ->
                when {
                    call.method != "openWorkbook" -> result.notImplemented()
                    pending != null -> result.error("busy", "Já há um arquivo em seleção.", null)
                    else -> {
                        pending = result
                        val chooser = Intent(Intent.ACTION_OPEN_DOCUMENT).apply {
                            addCategory(Intent.CATEGORY_OPENABLE)
                            type = "application/vnd.openxmlformats-officedocument.spreadsheetml.sheet"
                        }
                        try {
                            @Suppress("DEPRECATION")
                            startActivityForResult(chooser, PICK_WORKBOOK)
                        } catch (_: Exception) {
                            pending = null
                            result.error("picker", "O seletor de documentos não pôde ser aberto.", null)
                        }
                    }
                }
            }
    }

    @Deprecated("FlutterActivity forwards results through this callback.")
    override fun onActivityResult(requestCode: Int, resultCode: Int, data: Intent?) {
        super.onActivityResult(requestCode, resultCode, data)
        if (requestCode != PICK_WORKBOOK) return
        val result = pending ?: return
        val uri = data?.data
        if (resultCode != Activity.RESULT_OK || uri == null) {
            pending = null
            result.success(null)
            return
        }
        Thread {
            try {
                val bytes = contentResolver.openInputStream(uri)?.use { stream ->
                    val output = ByteArrayOutputStream()
                    val buffer = ByteArray(8192)
                    while (true) {
                        val read = stream.read(buffer)
                        if (read == -1) break
                        check(output.size() + read <= MAX_FILE_SIZE)
                        output.write(buffer, 0, read)
                    }
                    output.toByteArray()
                } ?: error("Documento indisponível")
                runOnUiThread {
                    pending = null
                    result.success(bytes)
                }
            } catch (_: Exception) {
                runOnUiThread {
                    pending = null
                    result.error("read", "Use um arquivo XLSX de até 10 MB.", null)
                }
            }
        }.start()
    }

    companion object {
        private const val PICK_WORKBOOK = 31
        private const val MAX_FILE_SIZE = 10 * 1024 * 1024
    }
}
