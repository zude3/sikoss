package id.sikos.sikos

import android.app.Activity
import android.content.ActivityNotFoundException
import android.content.ClipData
import android.content.Intent
import android.graphics.Canvas
import android.graphics.Color
import android.graphics.Paint
import android.graphics.Typeface
import android.graphics.pdf.PdfDocument
import android.net.Uri
import android.text.StaticLayout
import android.text.TextPaint
import androidx.core.content.FileProvider
import io.flutter.plugin.common.MethodCall
import io.flutter.plugin.common.MethodChannel
import java.io.File
import java.io.IOException
import java.io.OutputStream
import kotlin.concurrent.thread

class BookingPdfProvider : FileProvider()

internal class BookingPdfExport(private val activity: Activity) {
    companion object {
        const val CREATE_DOCUMENT = 36429
        private const val PDF_TYPE = "application/pdf"
    }

    private var pendingSave: Pair<BookingConfirmation, MethodChannel.Result>? = null

    @Suppress("DEPRECATION")
    fun export(call: MethodCall, result: MethodChannel.Result) {
        val code = call.argument<String>("code").orEmpty().trim()
        val property = call.argument<String>("property").orEmpty().trim()
        val room = call.argument<String>("room").orEmpty().trim()
        val startsOn = call.argument<String>("startsOn").orEmpty().trim()
        val lastDay = call.argument<String>("lastDay").orEmpty().trim()
        if (!code.matches(Regex("BK-[0-9]{4,}")) ||
            listOf(property, room, startsOn, lastDay).any { it.isBlank() || it == "–" }
        ) {
            result.error("INVALID_BOOKING", "Detail booking belum lengkap.", null)
            return
        }

        val confirmation = BookingConfirmation(code, property, room, startsOn, lastDay)
        if (call.argument<Boolean>("share") == true) {
            share(confirmation, result)
            return
        }
        if (pendingSave != null) {
            result.error("SAVE_IN_PROGRESS", "Pilih lokasi untuk PDF yang sedang disimpan.", null)
            return
        }

        pendingSave = confirmation to result
        try {
            val picker = Intent(Intent.ACTION_CREATE_DOCUMENT)
                .addCategory(Intent.CATEGORY_OPENABLE)
                .setType(PDF_TYPE)
                .putExtra(Intent.EXTRA_TITLE, confirmation.fileName)
            activity.startActivityForResult(picker, CREATE_DOCUMENT)
        } catch (_: ActivityNotFoundException) {
            pendingSave = null
            result.error("NO_PICKER", "Pemilih lokasi penyimpanan tidak tersedia.", null)
        }
    }

    fun finishSave(resultCode: Int, uri: Uri?) {
        val (confirmation, result) = pendingSave ?: return
        pendingSave = null
        if (resultCode != Activity.RESULT_OK) {
            result.success(false)
            return
        }
        if (uri == null) {
            result.error("NO_DESTINATION", "Lokasi penyimpanan tidak tersedia.", null)
            return
        }
        thread(name = "sikos-save-booking-pdf") {
            try {
                val stream = activity.contentResolver.openOutputStream(uri, "wt")
                    ?: throw IOException("Document provider did not open an output stream")
                stream.use(confirmation::writeTo)
                activity.runOnUiThread { result.success(true) }
            } catch (_: Exception) {
                activity.runOnUiThread {
                    result.error("SAVE_FAILED", "PDF konfirmasi gagal disimpan.", null)
                }
            }
        }
    }

    private fun share(confirmation: BookingConfirmation, result: MethodChannel.Result) {
        thread(name = "sikos-share-booking-pdf") {
            val uri = try {
                val directory = File(activity.cacheDir, "booking-pdf")
                directory.mkdirs()
                val file = File(directory, confirmation.fileName)
                file.outputStream().use(confirmation::writeTo)
                FileProvider.getUriForFile(activity, "${activity.packageName}.booking-pdf", file)
            } catch (_: Exception) {
                activity.runOnUiThread {
                    result.error("PDF_FAILED", "PDF konfirmasi gagal dibuat.", null)
                }
                return@thread
            }
            activity.runOnUiThread {
                val send = Intent(Intent.ACTION_SEND)
                    .setType(PDF_TYPE)
                    .putExtra(Intent.EXTRA_STREAM, uri)
                    .addFlags(Intent.FLAG_GRANT_READ_URI_PERMISSION)
                    .apply { clipData = ClipData.newUri(activity.contentResolver, confirmation.fileName, uri) }
                try {
                    activity.startActivity(Intent.createChooser(send, "Bagikan PDF booking"))
                    result.success(true)
                } catch (_: ActivityNotFoundException) {
                    result.error("NO_SHARE", "Menu berbagi tidak tersedia.", null)
                }
            }
        }
    }
}

internal data class BookingConfirmation(
    val code: String,
    val property: String,
    val room: String,
    val startsOn: String,
    val lastDay: String,
) {
    val fileName: String get() = "SiKos-Booking-$code.pdf"

    fun writeTo(output: OutputStream) {
        val document = PdfDocument()
        try {
            val page = document.startPage(PdfDocument.PageInfo.Builder(595, 842, 1).create())
            try {
                draw(page.canvas)
            } finally {
                document.finishPage(page)
            }
            document.writeTo(output)
        } finally {
            document.close()
        }
    }

    private fun draw(canvas: Canvas) {
        val ink = Color.rgb(22, 48, 61)
        val muted = Color.rgb(72, 99, 112)
        val header = Color.rgb(19, 58, 73)
        val fill = Paint(Paint.ANTI_ALIAS_FLAG)

        canvas.drawColor(Color.WHITE)
        fill.color = header
        canvas.drawRect(0f, 0f, 595f, 143f, fill)
        writeText(canvas, "SiKos", 40f, 32f, 20f, Color.WHITE, bold = true)
        writeText(canvas, "Konfirmasi booking", 40f, 71f, 32f, Color.WHITE, bold = true)

        fill.color = Color.rgb(237, 245, 247)
        canvas.drawRoundRect(40f, 177f, 555f, 261f, 10f, 10f, fill)
        writeText(canvas, "Kode booking", 59f, 190f, 13f, muted)
        writeText(canvas, code, 59f, 212f, 24f, ink, bold = true)

        val details = listOf(
            "Status" to "Disetujui",
            "Nama kos" to property,
            "Nomor kamar" to room,
            "Mulai sewa" to startsOn,
            "Hari terakhir sewa" to lastDay,
        )
        var top = 293f
        for ((label, value) in details) {
            writeText(canvas, label, 40f, top, 13f, muted)
            val height = writeText(canvas, value, 40f, top + 21f, 18f, ink, bold = true)
            top += height + 42f
        }
    }

    private fun writeText(
        canvas: Canvas,
        value: String,
        left: Float,
        top: Float,
        size: Float,
        color: Int,
        bold: Boolean = false,
    ): Int {
        val paint = TextPaint(Paint.ANTI_ALIAS_FLAG).apply {
            this.color = color
            textSize = size
            typeface = if (bold) Typeface.DEFAULT_BOLD else Typeface.DEFAULT
        }
        val layout = StaticLayout.Builder.obtain(value, 0, value.length, paint, (555f - left).toInt())
            .setIncludePad(false)
            .build()
        canvas.save()
        canvas.translate(left, top)
        layout.draw(canvas)
        canvas.restore()
        return layout.height
    }
}
