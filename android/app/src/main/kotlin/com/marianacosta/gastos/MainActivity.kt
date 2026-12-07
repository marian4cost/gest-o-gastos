package com.marianacosta.gastos

import android.app.Activity
import android.content.Intent
import android.content.pm.PackageManager
import android.graphics.Bitmap
import android.graphics.BitmapFactory
import android.graphics.Matrix
import android.media.ExifInterface
import android.net.Uri
import android.os.Build
import android.provider.OpenableColumns
import android.provider.Settings
import androidx.core.content.FileProvider
import com.tom_roush.pdfbox.android.PDFBoxResourceLoader
import com.tom_roush.pdfbox.pdmodel.PDDocument
import com.tom_roush.pdfbox.pdmodel.encryption.InvalidPasswordException
import com.tom_roush.pdfbox.text.PDFTextStripper
import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.EventChannel
import io.flutter.plugin.common.MethodChannel
import org.json.JSONObject
import java.io.ByteArrayOutputStream
import java.io.File
import java.io.FileInputStream
import java.io.Writer
import java.net.HttpURLConnection
import java.net.URI
import java.net.URL
import java.security.MessageDigest
import java.util.concurrent.Executors

class MainActivity : FlutterActivity() {
    private val localBackup by lazy { LocalBackup(this) }
    private val investmentCapture by lazy { InvestmentCapture(this) }
    private var pendingPicker: MethodChannel.Result? = null
    private var pendingInstaller: MethodChannel.Result? = null
    private var pendingPhoto: MethodChannel.Result? = null
    private var progressSink: EventChannel.EventSink? = null
    private val executor = Executors.newSingleThreadExecutor()

    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        localBackup.register(flutterEngine.dartExecutor.binaryMessenger)
        investmentCapture.register(flutterEngine.dartExecutor.binaryMessenger)
        if (packageName == OFFICIAL_PACKAGE) {
            UpdateNotifications(this).register(flutterEngine.dartExecutor.binaryMessenger)
        }

        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, "gastos/documentos")
            .setMethodCallHandler { call, result ->
                when (call.method) {
                    "openWorkbook" -> openDocumentPicker(result, PICK_WORKBOOK, XLSX_MIME)
                    "openStatement" -> openDocumentPicker(result, PICK_STATEMENT, "*/*")
                    else -> result.notImplemented()
                }
            }

        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, "gastos/profile")
            .setMethodCallHandler { call, result ->
                when (call.method) {
                    "appVersion" -> result.success(packageManager.getPackageInfo(packageName, 0).versionName)
                    "pickPhoto" -> {
                        if (pendingPhoto != null) {
                            result.error("busy", "Uma foto já está sendo escolhida.", null)
                        } else {
                            pendingPhoto = result
                            try {
                                startActivityForResult(
                                    Intent(Intent.ACTION_OPEN_DOCUMENT).apply {
                                        type = "image/*"
                                        addCategory(Intent.CATEGORY_OPENABLE)
                                    },
                                    PICK_PHOTO,
                                )
                            } catch (_: Exception) {
                                pendingPhoto = null
                                result.error("photo", "Não foi possível abrir as fotos do aparelho.", null)
                            }
                        }
                    }
                    else -> result.notImplemented()
                }
            }

        EventChannel(flutterEngine.dartExecutor.binaryMessenger, UPDATE_PROGRESS)
            .setStreamHandler(object : EventChannel.StreamHandler {
                override fun onListen(arguments: Any?, events: EventChannel.EventSink?) {
                    progressSink = events
                }

                override fun onCancel(arguments: Any?) {
                    progressSink = null
                }
            })

        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, UPDATES_CHANNEL)
            .setMethodCallHandler { call, result ->
                when (call.method) {
                    "check" -> executor.execute {
                        try {
                            val update = latestUpdate()
                            runOnUiThread { result.success(update) }
                        } catch (error: UpdateException) {
                            runOnUiThread { result.error(error.code, error.message, null) }
                        } catch (_: Exception) {
                            runOnUiThread {
                                result.error("network", "Não foi possível verificar atualizações.", null)
                            }
                        }
                    }

                    "install" -> {
                        if (pendingInstaller != null) {
                            result.error("busy", "Uma atualização já está em andamento.", null)
                        } else {
                            val tag = call.argument<String>("tag")
                            if (tag == null || !VERSION_TAG.matches(tag)) {
                                result.error("release", "Versão de atualização inválida.", null)
                            } else if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O &&
                                !packageManager.canRequestPackageInstalls()
                            ) {
                                requestInstallPermission(result)
                            } else {
                                pendingInstaller = result
                                beginDownload(tag, result)
                            }
                        }
                    }

                    else -> result.notImplemented()
                }
            }
    }

    private fun openDocumentPicker(result: MethodChannel.Result, requestCode: Int, mimeType: String) {
        if (pendingPicker != null) {
            result.error("busy", "Já há um arquivo em seleção.", null)
            return
        }
        pendingPicker = result
        val chooser = Intent(Intent.ACTION_OPEN_DOCUMENT).apply {
            addCategory(Intent.CATEGORY_OPENABLE)
            type = mimeType
            // */* deixa visíveis documentos com MIME genérico; a extensão do extrato
            // será validada após a pessoa escolher o arquivo.
            putExtra(Intent.EXTRA_LOCAL_ONLY, true)
        }
        try {
            startActivityForResult(chooser, requestCode)
        } catch (_: Exception) {
            pendingPicker = null
            result.error("seletor", "O seletor de documentos não pôde ser aberto.", null)
        }
    }

    override fun onActivityResult(requestCode: Int, resultCode: Int, data: Intent?) {
        super.onActivityResult(requestCode, resultCode, data)
        if (localBackup.onActivityResult(requestCode, resultCode, data)) return
        if (investmentCapture.onActivityResult(requestCode, resultCode, data)) return

        when (requestCode) {
            PICK_WORKBOOK -> readSelectedWorkbook(resultCode, data)
            PICK_STATEMENT -> readSelectedStatement(resultCode, data)
            PICK_PHOTO -> {
                val result = pendingPhoto ?: return
                pendingPhoto = null
                val uri = data?.data
                if (resultCode != Activity.RESULT_OK || uri == null) {
                    result.success(null)
                    return
                }
                executor.execute {
                    try {
                        val photo = copyProfilePhoto(uri)
                        runOnUiThread { result.success(photo.absolutePath) }
                    } catch (_: Exception) {
                        runOnUiThread { result.error("photo", "Use uma imagem válida de até 10 MB.", null) }
                    }
                }
            }
        }
    }

    private fun copyProfilePhoto(uri: Uri): File {
        val bytes = readDocumentBytes(uri)
        val bounds = BitmapFactory.Options().apply { inJustDecodeBounds = true }
        BitmapFactory.decodeByteArray(bytes, 0, bytes.size, bounds)
        require(bounds.outWidth > 0 && bounds.outHeight > 0)
        var sample = 1
        while (maxOf(bounds.outWidth, bounds.outHeight) / sample > 1024) sample *= 2
        val bitmap = BitmapFactory.decodeByteArray(
            bytes, 0, bytes.size, BitmapFactory.Options().apply { inSampleSize = sample },
        ) ?: error("Imagem inválida")
        val orientation = try {
            ExifInterface(bytes.inputStream()).getAttributeInt(
                ExifInterface.TAG_ORIENTATION, ExifInterface.ORIENTATION_NORMAL,
            )
        } catch (_: Exception) {
            ExifInterface.ORIENTATION_NORMAL
        }
        val matrix = Matrix()
        when (orientation) {
            ExifInterface.ORIENTATION_ROTATE_90 -> matrix.postRotate(90f)
            ExifInterface.ORIENTATION_ROTATE_180 -> matrix.postRotate(180f)
            ExifInterface.ORIENTATION_ROTATE_270 -> matrix.postRotate(270f)
            ExifInterface.ORIENTATION_FLIP_HORIZONTAL -> matrix.postScale(-1f, 1f)
            ExifInterface.ORIENTATION_FLIP_VERTICAL -> matrix.postScale(1f, -1f)
            ExifInterface.ORIENTATION_TRANSPOSE -> { matrix.postRotate(90f); matrix.postScale(-1f, 1f) }
            ExifInterface.ORIENTATION_TRANSVERSE -> { matrix.postRotate(270f); matrix.postScale(-1f, 1f) }
        }
        val normalized = Bitmap.createBitmap(bitmap, 0, 0, bitmap.width, bitmap.height, matrix, true)
        val directory = File(filesDir, "profile").apply { mkdirs() }
        val file = File.createTempFile("avatar-", ".jpg", directory)
        try {
            file.outputStream().use { check(normalized.compress(Bitmap.CompressFormat.JPEG, 88, it)) }
            return file
        } catch (error: Exception) {
            file.delete()
            throw error
        } finally {
            if (normalized !== bitmap) normalized.recycle()
            bitmap.recycle()
        }
    }

    private fun readSelectedWorkbook(resultCode: Int, data: Intent?) {
        val result = pendingPicker ?: return
        val uri = data?.data
        if (resultCode != Activity.RESULT_OK || uri == null) {
            pendingPicker = null
            result.success(null)
            return
        }
        executor.execute {
            try {
                val bytes = readDocumentBytes(uri)
                runOnUiThread {
                    pendingPicker = null
                    result.success(bytes)
                }
            } catch (_: Exception) {
                runOnUiThread {
                    pendingPicker = null
                    result.error("read", "Use um arquivo XLSX de até 10 MB.", null)
                }
            }
        }
    }

    private fun readSelectedStatement(resultCode: Int, data: Intent?) {
        val result = pendingPicker ?: return
        val uri = data?.data
        if (resultCode != Activity.RESULT_OK || uri == null) {
            pendingPicker = null
            result.success(null)
            return
        }
        executor.execute {
            try {
                val name = documentName(uri)
                if (!STATEMENT_EXTENSION.matches(name)) {
                    throw StatementException("formato", "Selecione um extrato com extensão .OFX, .CSV ou .PDF.")
                }
                val bytes = readDocumentBytes(uri)
                val document = if (name.endsWith(".pdf", ignoreCase = true)) {
                    mapOf("name" to name, "pdfText" to extractPdfText(bytes))
                } else {
                    mapOf("name" to name, "bytes" to bytes)
                }
                runOnUiThread {
                    pendingPicker = null
                    result.success(document)
                }
            } catch (error: StatementException) {
                runOnUiThread {
                    pendingPicker = null
                    result.error(error.code, error.message, null)
                }
            } catch (error: DocumentTooLargeException) {
                runOnUiThread {
                    pendingPicker = null
                    result.error("tamanho", error.message, null)
                }
            } catch (_: InvalidPasswordException) {
                runOnUiThread {
                    pendingPicker = null
                    result.error("senha", "Este PDF está protegido por senha e não pôde ser lido.", null)
                }
            } catch (error: PdfTextLimitException) {
                runOnUiThread {
                    pendingPicker = null
                    result.error("limite_pdf", error.message, null)
                }
            } catch (_: Exception) {
                runOnUiThread {
                    pendingPicker = null
                    result.error("leitura", "Não foi possível ler o extrato ou extrair o texto do PDF.", null)
                }
            }
        }
    }

    private fun extractPdfText(bytes: ByteArray): String {
        PDFBoxResourceLoader.init(applicationContext)
        PDDocument.load(bytes.inputStream()).use { document ->
            val pageCount = document.numberOfPages
            if (pageCount == 0) {
                throw StatementException("pdf_vazio", "O PDF não contém páginas para leitura.")
            }
            if (pageCount > MAX_PDF_PAGES) {
                throw PdfTextLimitException("O PDF deve ter no máximo $MAX_PDF_PAGES páginas.")
            }

            val stripper = PDFTextStripper().apply {
                setSortByPosition(true)
                setLineSeparator("\n")
            }
            val output = BoundedTextWriter(MAX_PDF_TEXT_CHARS)
            // Um único percurso evita reprocessar as páginas anteriores a cada chamada.
            stripper.writeText(document, output)
            val text = output.toString().trim()
            if (text.isEmpty()) {
                throw StatementException(
                    "pdf_sem_texto",
                    "Não encontrei texto selecionável neste PDF. PDFs digitalizados como imagem não são suportados.",
                )
            }
            return text
        }
    }

    private class BoundedTextWriter(private val maxChars: Int) : Writer() {
        private val text = StringBuilder()

        override fun write(chars: CharArray, offset: Int, length: Int) {
            if (text.length + length > maxChars) {
                throw PdfTextLimitException("O PDF excede o limite de $maxChars caracteres de texto.")
            }
            text.append(chars, offset, length)
        }

        override fun write(value: String, offset: Int, length: Int) {
            if (text.length + length > maxChars) {
                throw PdfTextLimitException("O PDF excede o limite de $maxChars caracteres de texto.")
            }
            text.append(value, offset, offset + length)
        }

        override fun flush() = Unit
        override fun close() = Unit
        override fun toString(): String = text.toString()
    }

    private fun readDocumentBytes(uri: Uri): ByteArray =
        contentResolver.openInputStream(uri)?.use { stream ->
            val output = ByteArrayOutputStream()
            val buffer = ByteArray(8192)
            while (true) {
                val count = stream.read(buffer)
                if (count < 0) break
                if (output.size() + count > MAX_WORKBOOK_SIZE) {
                    throw DocumentTooLargeException("O arquivo deve ter até 10 MB.")
                }
                output.write(buffer, 0, count)
            }
            output.toByteArray()
        } ?: throw IllegalStateException("Documento indisponível")

    private fun documentName(uri: Uri): String {
        val displayName = contentResolver.query(
            uri,
            arrayOf(OpenableColumns.DISPLAY_NAME),
            null,
            null,
            null,
        )?.use { cursor ->
            val index = cursor.getColumnIndex(OpenableColumns.DISPLAY_NAME)
            if (index >= 0 && cursor.moveToFirst()) cursor.getString(index) else null
        }
        return displayName?.takeIf { it.isNotBlank() }
            ?: Uri.decode(uri.lastPathSegment.orEmpty().substringAfterLast('/').substringAfterLast(':'))
    }

    private fun latestUpdate(): Map<String, Any>? {
        if (packageName != OFFICIAL_PACKAGE) return null
        val json = latestReleaseMetadata()
        if (json.optBoolean("draft") || json.optBoolean("prerelease")) return null
        val tag = json.optString("tag_name")
        if (!VERSION_TAG.matches(tag)) {
            throw UpdateException("release", "A release não possui uma versão estável válida.")
        }
        val latest = parseVersion(tag.removePrefix("v"))
        val currentVersion = packageManager.getPackageInfo(packageName, 0).versionName ?: "0.0.0"
        val comparison = compareVersions(latest, parseVersion(currentVersion))
        if (comparison < 0 || (comparison == 0 && !currentVersion.contains('-'))) return null

        val releaseUrl = URI(json.optString("html_url"))
        if (releaseUrl.scheme != "https" || releaseUrl.host != GITHUB_HOST ||
            releaseUrl.path != "/$REPOSITORY/releases/tag/$tag") {
            throw UpdateException("release", "A origem da release não é válida.")
        }
        val assets = json.optJSONArray("assets")
            ?: throw UpdateException("asset", "Esta versão ainda não tem um APK.")
        val matchingAssets = (0 until assets.length()).map { assets.getJSONObject(it) }
            .filter { it.optString("name") == APK_NAME }
        if (matchingAssets.size != 1) {
            throw UpdateException("asset", "Esta versão ainda não tem um APK Android.")
        }
        val asset = matchingAssets.single()
        val digest = asset.optString("digest")
        if (!SHA256.matches(digest.removePrefix("sha256:"))) {
            throw UpdateException("digest", "A release não publicou uma assinatura SHA-256 do APK.")
        }
        validateAssetUrl(asset, tag)
        return mapOf(
            "tag" to tag,
            "version" to tag.removePrefix("v"),
            "releaseNotes" to json.optString("body"),
            "size" to asset.optLong("size", 0L),
        )
    }

    private fun downloadAndVerify(tag: String): File {
        val release = releaseMetadataForTag(tag)
        if (release.optBoolean("draft") || release.optBoolean("prerelease") ||
            release.optString("tag_name") != tag) {
            throw UpdateException("release", "A release não está publicada como versão estável.")
        }
        val assets = release.optJSONArray("assets")
            ?: throw UpdateException("asset", "O APK não está disponível.")
        val matchingAssets = (0 until assets.length()).map { assets.getJSONObject(it) }
            .filter { it.optString("name") == APK_NAME }
        if (matchingAssets.size != 1) throw UpdateException("asset", "O APK não está disponível.")
        val asset = matchingAssets.single()
        val expectedDigest = asset.optString("digest").removePrefix("sha256:")
        if (!SHA256.matches(expectedDigest)) {
            throw UpdateException("digest", "A release não publicou uma assinatura SHA-256 válida.")
        }
        val downloadUri = validateAssetUrl(asset, tag)
        val expectedSize = asset.optLong("size")
        if (expectedSize <= 0 || expectedSize > MAX_APK_SIZE) {
            throw UpdateException("size", "O tamanho do APK da release é inválido.")
        }

        val directory = File(cacheDir, "updates").apply { mkdirs() }
        directory.listFiles()?.forEach { it.delete() }
        val file = File.createTempFile("gastos-update-", ".apk", directory)
        try {
            val connection = openHttps(URL(downloadUri.toString()), setOf(GITHUB_HOST))
            val actual = try {
                val length = connection.contentLengthLong
                if (length > MAX_APK_SIZE || (length > 0 && length != expectedSize)) {
                    throw UpdateException("size", "O tamanho baixado não corresponde à release.")
                }
                connection.inputStream.use { input ->
                    file.outputStream().use { output ->
                        val buffer = ByteArray(64 * 1024)
                        var written = 0L
                        while (true) {
                            val count = input.read(buffer)
                            if (count < 0) break
                            written += count
                            if (written > expectedSize || written > MAX_APK_SIZE) {
                                throw UpdateException("size", "O APK baixado excede o tamanho informado.")
                            }
                            output.write(buffer, 0, count)
                            runOnUiThread { progressSink?.success(written.toDouble() / expectedSize) }
                        }
                        if (written != expectedSize) {
                            throw UpdateException("size", "O download do APK foi interrompido.")
                        }
                    }
                }
                sha256(file)
            } finally {
                connection.disconnect()
            }
            if (!actual.equals(expectedDigest, ignoreCase = true)) {
                throw UpdateException("digest", "A verificação SHA-256 do APK falhou.")
            }
            validateApk(file, tag)
            return file
        } catch (error: Exception) {
            file.delete()
            throw error
        }
    }

    private fun latestReleaseMetadata(): JSONObject {
        val manifest = requestOptional(URL(LATEST_MANIFEST_URL), RELEASE_METADATA_HOSTS)
        if (manifest != null) return releaseFromManifest(manifest)
        val response = request(URL(LATEST_RELEASE_API), setOf(API_HOST))
        return JSONObject(response.toString(Charsets.UTF_8))
    }

    private fun releaseMetadataForTag(tag: String): JSONObject {
        val manifest = requestOptional(URL(LATEST_MANIFEST_URL), RELEASE_METADATA_HOSTS)
        if (manifest != null) {
            val release = releaseFromManifest(manifest)
            if (release.optString("tag_name") != tag) {
                throw UpdateException("release", "A versão disponível mudou. Verifique atualizações novamente.")
            }
            return release
        }
        val metadata = request(URL("$RELEASES_API/tags/$tag"), setOf(API_HOST))
        return JSONObject(metadata.toString(Charsets.UTF_8))
    }

    private fun releaseFromManifest(bytes: ByteArray): JSONObject {
        val manifest = try {
            JSONObject(bytes.toString(Charsets.UTF_8))
        } catch (_: org.json.JSONException) {
            throw UpdateException("manifest", "O manifesto da atualização está malformado.")
        }
        val tag = manifest.optString("tag")
        if (manifest.optString("format") != UPDATE_MANIFEST_FORMAT ||
            manifest.opt("version") != UPDATE_MANIFEST_VERSION ||
            !VERSION_TAG.matches(tag)) {
            throw UpdateException("manifest", "O manifesto da atualização não é válido.")
        }
        if (manifest.optString("apkName") != APK_NAME) {
            throw UpdateException("asset", "O manifesto não identifica o APK esperado.")
        }
        val sizeValue = manifest.opt("apkSize")
        if (sizeValue !is Number ||
            sizeValue.toDouble() != sizeValue.toLong().toDouble() ||
            sizeValue.toLong() <= 0 || sizeValue.toLong() > MAX_APK_SIZE) {
            throw UpdateException("size", "O tamanho do APK do manifesto é inválido.")
        }
        val digest = manifest.optString("apkSha256")
        if (!SHA256.matches(digest)) {
            throw UpdateException("digest", "O SHA-256 do APK do manifesto é inválido.")
        }
        val notes = manifest.optString("releaseNotes")
        if (notes.length > MAX_RELEASE_NOTES) {
            throw UpdateException("manifest", "As notas da atualização são muito grandes.")
        }

        val assetUrl = "$RELEASE_DOWNLOAD_BASE/$tag/$APK_NAME"
        return JSONObject()
            .put("draft", false)
            .put("prerelease", false)
            .put("tag_name", tag)
            .put("html_url", "$RELEASE_TAG_BASE/$tag")
            .put("body", notes)
            .put("assets", org.json.JSONArray().put(
                JSONObject()
                    .put("name", APK_NAME)
                    .put("size", sizeValue.toLong())
                    .put("digest", "sha256:$digest")
                    .put("browser_download_url", assetUrl),
            ))
    }

    private fun validateAssetUrl(asset: JSONObject, tag: String): URI {
        val download = URI(asset.optString("browser_download_url"))
        val expectedPath = "/$REPOSITORY/releases/download/$tag/$APK_NAME"
        if (download.scheme != "https" || download.host != GITHUB_HOST ||
            download.path != expectedPath) {
            throw UpdateException("asset", "O link do APK não pertence à release oficial.")
        }
        return download
    }

    private fun validateApk(file: File, tag: String) {
        val flags = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.P) {
            PackageManager.GET_SIGNING_CERTIFICATES
        } else {
            @Suppress("DEPRECATION")
            PackageManager.GET_SIGNATURES
        }
        val candidate = packageManager.getPackageArchiveInfo(file.absolutePath, flags)
            ?: throw UpdateException("apk", "O arquivo baixado não é um APK instalável.")
        if (candidate.packageName != packageName) {
            throw UpdateException("package", "O APK pertence a outro aplicativo.")
        }
        if (candidate.versionName != tag.removePrefix("v")) {
            throw UpdateException("version", "A versão interna do APK não corresponde à release.")
        }
        val candidateCode = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.P) {
            candidate.longVersionCode
        } else {
            @Suppress("DEPRECATION")
            candidate.versionCode.toLong()
        }
        val installed = packageManager.getPackageInfo(packageName, 0)
        val installedCode = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.P) {
            installed.longVersionCode
        } else {
            @Suppress("DEPRECATION")
            installed.versionCode.toLong()
        }
        if (candidateCode <= installedCode) {
            throw UpdateException("version", "Este APK não é mais novo que a versão instalada.")
        }

        val signers = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.P) {
            candidate.signingInfo?.apkContentsSigners
        } else {
            @Suppress("DEPRECATION")
            candidate.signatures
        }
        if (signers.isNullOrEmpty() || signers.size != 1) {
            throw UpdateException("signature", "A assinatura do APK não corresponde ao app.")
        }
        val trusted = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.P) {
            packageManager.hasSigningCertificate(
                packageName,
                signers.single().toByteArray(),
                PackageManager.CERT_INPUT_RAW_X509,
            )
        } else {
            @Suppress("DEPRECATION")
            installed.signatures?.singleOrNull()?.toByteArray()?.contentEquals(
                signers.single().toByteArray(),
            ) == true
        }
        if (!trusted) throw UpdateException("signature", "A assinatura do APK não corresponde ao app.")
    }

    private fun askToInstall(file: File) {
        val result = pendingInstaller ?: return
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O && !packageManager.canRequestPackageInstalls()) {
            pendingInstaller = null
            file.delete()
            result.error("permission", "A permissão de instalação foi removida durante o download. Tente novamente.", null)
            return
        }
        launchInstaller(file)
    }

    private fun requestInstallPermission(result: MethodChannel.Result) {
        try {
            startActivity(
                Intent(Settings.ACTION_MANAGE_UNKNOWN_APP_SOURCES, Uri.parse("package:$packageName")),
            )
            result.error(
                "permission",
                "Permita a instalação pelo app nas configurações do Android e toque em Atualizar novamente.",
                null,
            )
        } catch (_: Exception) {
            result.error("permission", "Abra as configurações do Android para permitir atualizações pelo app.", null)
        }
    }

    private fun beginDownload(tag: String, result: MethodChannel.Result) {
        executor.execute {
            try {
                val file = downloadAndVerify(tag)
                runOnUiThread { askToInstall(file) }
            } catch (error: UpdateException) {
                runOnUiThread {
                    pendingInstaller = null
                    result.error(error.code, error.message, null)
                }
            } catch (_: Exception) {
                runOnUiThread {
                    pendingInstaller = null
                    result.error("download", "Não foi possível baixar a atualização.", null)
                }
            }
        }
    }

    private fun launchInstaller(file: File) {
        val result = pendingInstaller ?: return
        try {
            val uri = FileProvider.getUriForFile(this, "$packageName.updates", file)
            val installer = Intent(Intent.ACTION_VIEW).apply {
                setDataAndType(uri, APK_MIME)
                addFlags(Intent.FLAG_GRANT_READ_URI_PERMISSION or Intent.FLAG_ACTIVITY_NEW_TASK)
            }
            startActivity(installer)
            pendingInstaller = null
            result.success(null)
        } catch (_: Exception) {
            pendingInstaller = null
            file.delete()
            result.error("installer", "O Android não conseguiu abrir o instalador do APK.", null)
        }
    }

    private fun compareVersions(first: List<Int>, second: List<Int>): Int {
        for (index in 0 until maxOf(first.size, second.size)) {
            val comparison = (first.getOrElse(index) { 0 }).compareTo(second.getOrElse(index) { 0 })
            if (comparison != 0) return comparison
        }
        return 0
    }

    private fun parseVersion(source: String): List<Int> =
        source.substringBefore('-').substringBefore('+').split('.')
            .map { it.toIntOrNull() ?: 0 }

    private fun request(
        url: URL,
        allowedHosts: Set<String>,
        rateLimitSubject: String = "consultas de atualização",
    ): ByteArray {
        val connection = openHttps(url, allowedHosts, rateLimitSubject = rateLimitSubject)
        try {
            return readResponse(connection, rateLimitSubject)
        } finally {
            connection.disconnect()
        }
    }

    private fun requestOptional(
        url: URL,
        allowedHosts: Set<String>,
        rateLimitSubject: String = "consultas de atualização",
    ): ByteArray? {
        val connection = openHttps(
            url,
            allowedHosts,
            allowNotFound = true,
            rateLimitSubject = rateLimitSubject,
        )
        try {
            if (connection.responseCode == HttpURLConnection.HTTP_NOT_FOUND) return null
            return readResponse(connection, rateLimitSubject)
        } finally {
            connection.disconnect()
        }
    }

    private fun readResponse(
        connection: HttpURLConnection,
        rateLimitSubject: String,
    ): ByteArray {
        if (connection.responseCode == 403 || connection.responseCode == 429) {
            throw rateLimitError(rateLimitSubject)
        }
        if (connection.responseCode != HttpURLConnection.HTTP_OK) {
            throw UpdateException("release", "O GitHub não retornou uma release disponível.")
        }
        return connection.inputStream.use { input ->
            val output = ByteArrayOutputStream()
            val buffer = ByteArray(16 * 1024)
            while (true) {
                val count = input.read(buffer)
                if (count < 0) break
                if (output.size() + count > MAX_RESPONSE_SIZE) {
                    throw UpdateException("response", "A resposta da release é muito grande.")
                }
                output.write(buffer, 0, count)
            }
            output.toByteArray()
        }
    }

    private fun rateLimitError(subject: String) = UpdateException(
        "rate_limit",
        "O GitHub limitou $subject temporariamente. Tente mais tarde.",
    )

    private fun openHttps(
        initial: URL,
        allowedHosts: Set<String>,
        allowNotFound: Boolean = false,
        rateLimitSubject: String = "o download",
    ): HttpURLConnection {
        var url = initial
        repeat(MAX_REDIRECTS + 1) { redirect ->
            val allowed = allowedHosts.any { url.host.equals(it, ignoreCase = true) } ||
                (redirect > 0 && RELEASE_ASSET_HOSTS.any {
                    url.host.equals(it, ignoreCase = true) || url.host.endsWith(".$it", ignoreCase = true)
                })
            if (url.protocol != "https" || !allowed) {
                throw UpdateException("origin", "O servidor de download não é confiável.")
            }
            val connection = (url.openConnection() as HttpURLConnection).apply {
                instanceFollowRedirects = false
                connectTimeout = NETWORK_TIMEOUT
                readTimeout = NETWORK_TIMEOUT
                setRequestProperty("User-Agent", USER_AGENT)
                setRequestProperty("Accept", "application/vnd.github+json")
                setRequestProperty("X-GitHub-Api-Version", "2022-11-28")
            }
            val status = connection.responseCode
            if (status in 300..399) {
                val location = connection.getHeaderField("Location")
                connection.disconnect()
                if (location == null || redirect == MAX_REDIRECTS) {
                    throw UpdateException("redirect", "O download do APK foi redirecionado de forma inválida.")
                }
                url = URL(url, location)
            } else {
                if (status == HttpURLConnection.HTTP_NOT_FOUND && allowNotFound) {
                    return connection
                }
                if (status !in 200..299) {
                    connection.disconnect()
                    if (status == 403 || status == 429) {
                        throw rateLimitError(rateLimitSubject)
                    }
                    throw UpdateException("download", "O servidor não disponibilizou o APK.")
                }
                return connection
            }
        }
        throw UpdateException("redirect", "O download do APK foi redirecionado de forma inválida.")
    }

    private fun sha256(file: File): String {
        val digest = MessageDigest.getInstance("SHA-256")
        FileInputStream(file).use { stream ->
            val buffer = ByteArray(64 * 1024)
            while (true) {
                val count = stream.read(buffer)
                if (count < 0) break
                digest.update(buffer, 0, count)
            }
        }
        return digest.digest().joinToString("") { "%02x".format(it) }
    }

    override fun onDestroy() {
        executor.shutdownNow()
        super.onDestroy()
    }

    private class UpdateException(val code: String, override val message: String) : Exception(message)
    private class StatementException(val code: String, override val message: String) : Exception(message)
    private class DocumentTooLargeException(override val message: String) : Exception(message)
    private class PdfTextLimitException(override val message: String) : Exception(message)

    companion object {
        private const val UPDATES_CHANNEL = "gastos/updates"
        private const val UPDATE_PROGRESS = "gastos/updates/progress"
        private const val PICK_WORKBOOK = 31
        private const val PICK_STATEMENT = 33
        private const val PICK_PHOTO = 34
        private const val MAX_WORKBOOK_SIZE = 10 * 1024 * 1024
        private const val MAX_PDF_PAGES = 200
        private const val MAX_PDF_TEXT_CHARS = 500_000
        private const val MAX_APK_SIZE = 200L * 1024 * 1024
        private const val MAX_RESPONSE_SIZE = 2 * 1024 * 1024
        private const val MAX_RELEASE_NOTES = 16 * 1024
        private const val MAX_REDIRECTS = 4
        private const val NETWORK_TIMEOUT = 20_000
        private const val GITHUB_HOST = "github.com"
        private const val API_HOST = "api.github.com"
        private const val REPOSITORY = "marian4cost/gest-o-gastos"
        private const val APK_NAME = "gestao-gastos-android.apk"
        private const val UPDATE_MANIFEST_NAME = "gestao-gastos-update.json"
        private const val UPDATE_MANIFEST_FORMAT = "gestao-gastos-update"
        private const val UPDATE_MANIFEST_VERSION = 1
        private const val OFFICIAL_PACKAGE = "com.marianacosta.gastos.app"
        private const val APK_MIME = "application/vnd.android.package-archive"
        private const val XLSX_MIME = "application/vnd.openxmlformats-officedocument.spreadsheetml.sheet"
        private const val RELEASES_API = "https://api.github.com/repos/$REPOSITORY/releases"
        private const val LATEST_RELEASE_API = "$RELEASES_API/latest"
        private const val RELEASE_DOWNLOAD_BASE = "https://github.com/$REPOSITORY/releases/download"
        private const val RELEASE_TAG_BASE = "https://github.com/$REPOSITORY/releases/tag"
        private const val LATEST_MANIFEST_URL = "https://github.com/$REPOSITORY/releases/latest/download/$UPDATE_MANIFEST_NAME"
        private const val USER_AGENT = "GestaoDeGastos-Android"
        private val VERSION_TAG = Regex("""^v\d+\.\d+\.\d+$""")
        private val SHA256 = Regex("""^[a-fA-F0-9]{64}$""")
        private val STATEMENT_EXTENSION = Regex("""(?i)^.+\.(ofx|csv|pdf)$""")
        private val RELEASE_ASSET_HOSTS = setOf("githubusercontent.com")
        private val RELEASE_METADATA_HOSTS = setOf(GITHUB_HOST)
    }
}
