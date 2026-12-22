package io.github.niranjan_7.valey

import android.content.Context
import android.graphics.Bitmap
import android.graphics.Color
import android.graphics.pdf.PdfRenderer
import android.os.Handler
import android.os.Looper
import android.os.Parcel
import android.os.ParcelFileDescriptor
import android.os.SharedMemory
import android.util.Log
import android.system.OsConstants
import io.flutter.plugin.common.BinaryMessenger
import io.flutter.plugin.common.MethodChannel
import java.io.ByteArrayOutputStream
import java.io.File
import java.util.concurrent.Executors

/**
 * Renders a PDF that lives only in memory, using Android's own PdfRenderer.
 *
 * PdfRenderer needs a seekable file descriptor. Packages like `pdfx` get one by
 * writing the decrypted PDF to a plain file in the cache. This class avoids
 * that:
 *
 * 1. Preferred: the bytes go into anonymous shared memory ([SharedMemory]),
 *    which has a file descriptor but no file on disk.
 * 2. Fallback, if the phone doesn't accept that: a file in the app's private
 *    no-backup folder that is deleted *immediately after it is opened*. It has
 *    no name from then on, so nothing can find it, and the system frees it
 *    when the viewer closes or the app dies.
 *
 * Pages are rendered to PNG one at a time on a background thread.
 */
class SecurePdf(private val context: Context, messenger: BinaryMessenger) {
    companion object {
        const val CHANNEL = "io.github.niranjan_7.valey/pdf"
        private const val TAG = "ValeyPdf"
        private const val MAX_WIDTH_PX = 2000
        private const val MAX_HEIGHT_PX = 4000
    }

    private class Session(val renderer: PdfRenderer, val fd: ParcelFileDescriptor)

    private val sessions = HashMap<Int, Session>()
    private var nextId = 1
    private val worker = Executors.newSingleThreadExecutor()
    private val main = Handler(Looper.getMainLooper())

    init {
        MethodChannel(messenger, CHANNEL).setMethodCallHandler { call, result ->
            when (call.method) {
                "open" -> {
                    val bytes = call.argument<ByteArray>("bytes")
                    if (bytes == null) {
                        result.error("ARG", "bytes is required", null)
                        return@setMethodCallHandler
                    }
                    runAsync(result) { open(bytes) }
                }
                "render" -> {
                    val id = call.argument<Int>("id")
                    val page = call.argument<Int>("page")
                    val width = call.argument<Int>("width")
                    if (id == null || page == null || width == null) {
                        result.error("ARG", "id, page and width are required", null)
                        return@setMethodCallHandler
                    }
                    runAsync(result) { render(id, page, width) }
                }
                "close" -> {
                    val id = call.argument<Int>("id")
                    runAsync(result) { if (id != null) close(id); null }
                }
                else -> result.notImplemented()
            }
        }
    }

    /** Runs [work] off the main thread and delivers its outcome back on it. */
    private fun runAsync(result: MethodChannel.Result, work: () -> Any?) {
        worker.execute {
            try {
                val value = work()
                main.post { result.success(value) }
            } catch (e: Throwable) {
                main.post { result.error("PDF", e.message ?: e.javaClass.simpleName, null) }
            }
        }
    }

    private fun open(bytes: ByteArray): Map<String, Int> {
        var fd: ParcelFileDescriptor? = null
        var renderer: PdfRenderer? = null
        var viaMemory = true

        try {
            fd = openInMemory(bytes)
            renderer = PdfRenderer(fd)
        } catch (_: Throwable) {
            // The phone's PDF renderer can't read this kind of descriptor, or the
            // data isn't a valid PDF. Retry via the deleted-file route below; if
            // the data really is invalid, that attempt throws the real error.
            fd?.close()
            fd = null
            renderer = null
        }

        if (renderer == null) {
            viaMemory = false
            val fileFd = openViaDeletedFile(bytes)
            try {
                renderer = PdfRenderer(fileFd)
                fd = fileFd
            } catch (e: Throwable) {
                fileFd.close()
                throw e
            }
        }
        return register(renderer!!, fd!!)
    }

    private fun register(renderer: PdfRenderer, fd: ParcelFileDescriptor): Map<String, Int> {
        val id = nextId++
        sessions[id] = Session(renderer, fd)
        return mapOf("id" to id, "pageCount" to renderer.pageCount)
    }

    private fun openInMemory(bytes: ByteArray): ParcelFileDescriptor {
        val shm = SharedMemory.create("valey-pdf", bytes.size)
        try {
            val buffer = shm.mapReadWrite()
            buffer.put(bytes)
            SharedMemory.unmap(buffer)
            shm.setProtect(OsConstants.PROT_READ)
            // SharedMemory exposes no public descriptor getter, but writing it to
            // a Parcel and reading it back yields a duplicate we can use.
            val parcel = Parcel.obtain()
            try {
                shm.writeToParcel(parcel, 0)
                parcel.setDataPosition(0)
                return parcel.readFileDescriptor()
            } finally {
                parcel.recycle()
            }
        } finally {
            shm.close()
        }
    }

    private fun openViaDeletedFile(bytes: ByteArray): ParcelFileDescriptor {
        val file = File.createTempFile("v", null, context.noBackupFilesDir)
        try {
            file.writeBytes(bytes)
            return ParcelFileDescriptor.open(file, ParcelFileDescriptor.MODE_READ_ONLY)
        } finally {
            file.delete() // the open descriptor keeps working; the name is gone
        }
    }

    private fun render(id: Int, pageIndex: Int, widthPx: Int): ByteArray {
        val session = sessions[id] ?: throw IllegalStateException("PDF is closed")
        session.renderer.openPage(pageIndex).use { page ->
            var w = widthPx.coerceIn(100, MAX_WIDTH_PX)
            var h = (page.height.toFloat() * w / page.width).toInt().coerceAtLeast(1)
            if (h > MAX_HEIGHT_PX) {
                w = (w.toFloat() * MAX_HEIGHT_PX / h).toInt().coerceAtLeast(1)
                h = MAX_HEIGHT_PX
            }
            val bitmap = Bitmap.createBitmap(w, h, Bitmap.Config.ARGB_8888)
            try {
                bitmap.eraseColor(Color.WHITE) // PdfRenderer leaves the background transparent
                page.render(bitmap, null, null, PdfRenderer.Page.RENDER_MODE_FOR_DISPLAY)
                val out = ByteArrayOutputStream()
                bitmap.compress(Bitmap.CompressFormat.PNG, 100, out)
                return out.toByteArray()
            } finally {
                bitmap.recycle()
            }
        }
    }

    private fun close(id: Int) {
        sessions.remove(id)?.let {
            try { it.renderer.close() } catch (_: Throwable) {}
            try { it.fd.close() } catch (_: Throwable) {}
        }
    }

    /** Closes every open PDF. Called when the activity goes away. */
    fun closeAll() {
        worker.execute { sessions.keys.toList().forEach { close(it) } }
    }
}
