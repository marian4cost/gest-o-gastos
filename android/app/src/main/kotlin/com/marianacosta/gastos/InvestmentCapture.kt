package com.marianacosta.gastos

import android.app.Activity
import android.content.Intent
import android.net.Uri
import android.graphics.Bitmap
import android.graphics.BitmapFactory
import android.media.ExifInterface
import android.os.Build
import java.io.ByteArrayInputStream
import java.io.ByteArrayOutputStream
import java.io.IOException
import android.provider.OpenableColumns
import com.google.mlkit.vision.common.InputImage
import com.google.mlkit.vision.text.TextRecognition
import com.google.mlkit.vision.text.latin.TextRecognizerOptions
import io.flutter.plugin.common.BinaryMessenger
import io.flutter.plugin.common.MethodChannel

/** Bundled Latin OCR: images stay in memory and are never copied or uploaded. */
class InvestmentCapture(private val activity: Activity) {
    private var pending: MethodChannel.Result? = null

    fun register(messenger: BinaryMessenger) {
        MethodChannel(messenger, "gastos/investments").setMethodCallHandler { call, result ->
            if (call.method != "pickImages") {
                result.notImplemented()
            } else if (pending != null) {
                result.error("busy", "Já há imagens em leitura.", null)
            } else {
                pending = result
                try {
                    activity.startActivityForResult(Intent(Intent.ACTION_OPEN_DOCUMENT).apply {
                        type = "image/*"
                        addCategory(Intent.CATEGORY_OPENABLE)
                        putExtra(Intent.EXTRA_ALLOW_MULTIPLE, true)
                        putExtra(Intent.EXTRA_LOCAL_ONLY, true)
                        addFlags(Intent.FLAG_GRANT_READ_URI_PERMISSION)
                    }, REQUEST_IMAGES)
                } catch (_: Exception) {
                    pending = null
                    result.error("picker", "Não foi possível abrir as imagens.", null)
                }
            }
        }
    }

    fun onActivityResult(requestCode: Int, resultCode: Int, data: Intent?): Boolean {
        if (requestCode != REQUEST_IMAGES) return false
        val result = pending ?: return true
        if (resultCode != Activity.RESULT_OK || data == null) {
            pending = null
            result.success(emptyList<Map<String, String>>())
            return true
        }
        val uris = mutableListOf<Uri>()
        data.clipData?.let { clips ->
            for (index in 0 until clips.itemCount) uris.add(clips.getItemAt(index).uri)
        }
        data.data?.let { uris.add(it) }
        val selected = uris.distinct()
        if (selected.size > 20) {
            pending = null
            result.error("limit", "Selecione até 20 imagens por vez.", null)
            return true
        }
        val recognizer = TextRecognition.getClient(TextRecognizerOptions.DEFAULT_OPTIONS)
        val output = mutableListOf<Map<String, String>>()
        fun finish() {
            recognizer.close()
            pending = null
            result.success(output)
        }
        fun read(index: Int) {
            if (index >= selected.size) { finish(); return }
            val uri = selected[index]
            val name = try {
                activity.contentResolver.query(uri, arrayOf(OpenableColumns.DISPLAY_NAME), null, null, null)?.use { cursor ->
                    if (cursor.moveToFirst()) cursor.getString(0) else null
                } ?: "Imagem ${index + 1}"
            } catch (_: Exception) { "Imagem ${index + 1}" }
            try {
                val (bitmap, rotation) = boundedImage(uri)
                val image = InputImage.fromBitmap(bitmap, rotation)
                recognizer.process(image).addOnSuccessListener { recognized ->
                    // Preserve rows across independent text blocks (label on the left,
                    // value on the right), rather than concatenating whole columns.
                    val lines = recognized.textBlocks.flatMap { it.lines }
                        .sortedBy { it.boundingBox?.top ?: Int.MAX_VALUE }
                    val rows = mutableListOf<MutableList<com.google.mlkit.vision.text.Text.Line>>()
                    for (line in lines) {
                        val box = line.boundingBox
                        val previous = rows.lastOrNull()
                        val anchor = previous?.firstOrNull()?.boundingBox
                        if (box != null && anchor != null &&
                            kotlin.math.abs(box.centerY() - anchor.centerY()) <=
                            minOf(box.height(), anchor.height()) * 0.55) {
                            previous!!.add(line)
                        } else rows.add(mutableListOf(line))
                    }
                    val text = rows.joinToString("\n") { row ->
                        row.sortedBy { it.boundingBox?.left ?: 0 }.joinToString(" ") { it.text }
                    }
                    output.add(mapOf("name" to name, "text" to text))
                    bitmap.recycle()
                    read(index + 1)
                }.addOnFailureListener {
                    bitmap.recycle()
                    output.add(mapOf("name" to name, "text" to "", "error" to "OCR indisponível nesta imagem. Preencha manualmente."))
                    read(index + 1)
                }
            } catch (_: Exception) {
                output.add(mapOf("name" to name, "text" to "", "error" to "Imagem inválida ou acima do limite de 20 MB. Escolha um print menor ou preencha manualmente."))
                read(index + 1)
            } catch (_: OutOfMemoryError) {
                output.add(mapOf("name" to name, "text" to "", "error" to "Memória insuficiente para esta imagem. Escolha um print menor ou preencha manualmente."))
                read(index + 1)
            }
        }
        read(0)
        return true
    }

    private fun boundedImage(uri: Uri): Pair<Bitmap, Int> {
        val bytes = activity.contentResolver.openInputStream(uri)?.use { stream ->
            val output = ByteArrayOutputStream()
            val buffer = ByteArray(16384)
            var total = 0
            while (true) {
                val count = stream.read(buffer)
                if (count < 0) break
                total += count
                if (total > 20 * 1024 * 1024) throw IOException("Image too large")
                output.write(buffer, 0, count)
            }
            output.toByteArray()
        } ?: throw IOException("Unreadable image")
        val bounds = BitmapFactory.Options().apply { inJustDecodeBounds = true }
        BitmapFactory.decodeByteArray(bytes, 0, bytes.size, bounds)
        if (bounds.outWidth <= 0 || bounds.outHeight <= 0) throw IOException("Invalid image")
        var sample = 1
        while (bounds.outWidth / sample > 3200 || bounds.outHeight / sample > 3200) sample *= 2
        val options = BitmapFactory.Options().apply {
            inSampleSize = sample
            inPreferredConfig = Bitmap.Config.ARGB_8888
        }
        val bitmap = BitmapFactory.decodeByteArray(bytes, 0, bytes.size, options)
            ?: throw IOException("Cannot decode image")
        val rotation = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.N) {
            try {
                val orientation = ExifInterface(ByteArrayInputStream(bytes))
                    .getAttributeInt(ExifInterface.TAG_ORIENTATION, ExifInterface.ORIENTATION_NORMAL)
                when (orientation) {
                    ExifInterface.ORIENTATION_ROTATE_90 -> 90
                    ExifInterface.ORIENTATION_ROTATE_180 -> 180
                    ExifInterface.ORIENTATION_ROTATE_270 -> 270
                    else -> 0
                }
            } catch (_: Exception) { 0 }
        } else 0
        return Pair(bitmap, rotation)
    }

    companion object { private const val REQUEST_IMAGES = 8051 }
}
