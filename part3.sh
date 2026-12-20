mkdir -p app/src/main/java/com/psxautofarm/app/{capture,service,overlay}

cat <<'EOF' > app/src/main/java/com/psxautofarm/app/capture/ScreenCaptureManager.kt
package com.psxautofarm.app.capture

import android.content.Context
import android.content.Intent
import android.graphics.Bitmap
import android.graphics.PixelFormat
import android.hardware.display.DisplayManager
import android.hardware.display.VirtualDisplay
import android.media.ImageReader
import android.media.projection.MediaProjection
import android.media.projection.MediaProjectionManager
import android.os.Build
import android.os.Handler
import android.os.Looper
import android.util.DisplayMetrics
import android.view.WindowManager

class ScreenCaptureManager(
    private val context: Context,
    private val onProjectionStopped: () -> Unit
) {
    private val projectionManager =
        context.getSystemService(Context.MEDIA_PROJECTION_SERVICE) as MediaProjectionManager
    private val windowManager =
        context.getSystemService(Context.WINDOW_SERVICE) as WindowManager

    private var mediaProjection: MediaProjection? = null
    private var virtualDisplay: VirtualDisplay? = null
    private var imageReader: ImageReader? = null

    private var captureWidth: Int = 640
    private var captureHeight: Int = 360
    private var densityDpi: Int = DisplayMetrics.DENSITY_DEFAULT

    var screenWidthPx: Int = 1080
        private set
    var screenHeightPx: Int = 2400
        private set

    private val projectionCallback = object : MediaProjection.Callback() {
        override fun onStop() {
            release()
            onProjectionStopped()
        }
    }

    fun start(resultCode: Int, data: Intent) {
        stopProjectionOnly()
        val projection = projectionManager.getMediaProjection(resultCode, data)
        mediaProjection = projection
        projection.registerCallback(projectionCallback, Handler(Looper.getMainLooper()))
        recreateVirtualDisplay()
    }

    fun updateDisplayMetricsIfChanged() {
        val (newW, newH, _) = readRealScreenMetrics()
        if (newW != screenWidthPx || newH != screenHeightPx) {
            if (mediaProjection != null) {
                recreateVirtualDisplay()
            }
        }
    }

    @Synchronized
    private fun recreateVirtualDisplay() {
        virtualDisplay?.release()
        virtualDisplay = null
        imageReader?.close()
        imageReader = null

        val (realW, realH, dpi) = readRealScreenMetrics()
        screenWidthPx = realW
        screenHeightPx = realH
        densityDpi = dpi

        captureWidth = (realW / 2).coerceAtLeast(320)
        captureHeight = (realH / 2).coerceAtLeast(240)

        val reader = ImageReader.newInstance(
            captureWidth,
            captureHeight,
            PixelFormat.RGBA_8888,
            2
        )
        imageReader = reader

        virtualDisplay = mediaProjection?.createVirtualDisplay(
            "PSXAutoFarmDisplay",
            captureWidth,
            captureHeight,
            dpi / 2,
            DisplayManager.VIRTUAL_DISPLAY_FLAG_AUTO_MIRROR,
            reader.surface,
            null,
            null
        )
    }

    @Synchronized
    fun captureLatestBitmap(): Bitmap? {
        val reader = imageReader ?: return null
        val image = reader.acquireLatestImage() ?: return null
        return try {
            val plane = image.planes[0]
            val buffer = plane.buffer
            val pixelStride = plane.pixelStride
            val rowStride = plane.rowStride
            val rowPadding = rowStride - pixelStride * captureWidth

            val paddedWidth = captureWidth + rowPadding / pixelStride
            val paddedBitmap = Bitmap.createBitmap(
                paddedWidth,
                captureHeight,
                Bitmap.Config.ARGB_8888
            )
            paddedBitmap.copyPixelsFromBuffer(buffer)

            if (rowPadding == 0) {
                paddedBitmap
            } else {
                val cropped = Bitmap.createBitmap(paddedBitmap, 0, 0, captureWidth, captureHeight)
                paddedBitmap.recycle()
                cropped
            }
        } catch (_: Throwable) {
            null
        } finally {
            image.close()
        }
    }

    private fun readRealScreenMetrics(): Triple<Int, Int, Int> {
        val dpi = context.resources.displayMetrics.densityDpi
        return if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.R) {
            val bounds = windowManager.currentWindowMetrics.bounds
            Triple(bounds.width(), bounds.height(), dpi)
        } else {
            val metrics = DisplayMetrics()
            @Suppress("DEPRECATION")
            windowManager.defaultDisplay.getRealMetrics(metrics)
            Triple(metrics.widthPixels, metrics.heightPixels, metrics.densityDpi)
        }
    }

    private fun stopProjectionOnly() {
        virtualDisplay?.release()
        virtualDisplay = null
        imageReader?.close()
        imageReader = null
        mediaProjection?.unregisterCallback(projectionCallback)
        mediaProjection?.stop()
        mediaProjection = null
    }

    @Synchronized
    fun release() {
        stopProjectionOnly()
    }
}
EOF

cat <<'EOF' > app/src/main/java/com/psxautofarm/app/service/AutoTapAccessibilityService.kt
package com.psxautofarm.app.service

import android.accessibilityservice.AccessibilityService
import android.accessibilityservice.GestureDescription
import android.graphics.Path
import android.view.accessibility.AccessibilityEvent
import kotlinx.coroutines.flow.MutableStateFlow
import kotlinx.coroutines.flow.StateFlow
import kotlinx.coroutines.suspendCancellableCoroutine
import kotlin.coroutines.resume

class AutoTapAccessibilityService : AccessibilityService() {

    override fun onServiceConnected() {
        super.onServiceConnected()
        instance = this
        _connected.value = true
    }

    override fun onAccessibilityEvent(event: AccessibilityEvent?) {
    }

    override fun onInterrupt() {
        _connected.value = false
    }

    override fun onDestroy() {
        super.onDestroy()
        if (instance === this) {
            instance = null
        }
        _connected.value = false
    }

    suspend fun tapNormalized(
        normX: Float,
        normY: Float,
        screenWidth: Int,
        screenHeight: Int
    ): Boolean {
        val x = (normX.coerceIn(0.02f, 0.98f) * screenWidth)
        val y = (normY.coerceIn(0.02f, 0.98f) * screenHeight)

        val path = Path().apply {
            moveTo(x, y)
        }
        val stroke = GestureDescription.StrokeDescription(path, 0L, 65L)
        val gesture = GestureDescription.Builder().addStroke(stroke).build()

        return dispatchGestureSuspend(gesture)
    }

    suspend fun swipeRotateCamera(screenWidth: Int, screenHeight: Int): Boolean {
        val startX = screenWidth * 0.72f
        val endX = screenWidth * 0.45f
        val y = screenHeight * 0.38f

        val path = Path().apply {
            moveTo(startX, y)
            lineTo(endX, y)
        }
        val stroke = GestureDescription.StrokeDescription(path, 0L, 260L)
        val gesture = GestureDescription.Builder().addStroke(stroke).build()

        return dispatchGestureSuspend(gesture)
    }

    private suspend fun dispatchGestureSuspend(gesture: GestureDescription): Boolean {
        return suspendCancellableCoroutine { cont ->
            val dispatched = dispatchGesture(
                gesture,
                object : GestureResultCallback() {
                    override fun onCompleted(gestureDescription: GestureDescription?) {
                        if (cont.isActive) cont.resume(true)
                    }

                    override fun onCancelled(gestureDescription: GestureDescription?) {
                        if (cont.isActive) cont.resume(false)
                    }
                },
                null
            )
            if (!dispatched && cont.isActive) {
                cont.resume(false)
            }
        }
    }

    companion object {
        @Volatile
        private var instance: AutoTapAccessibilityService? = null

        private val _connected = MutableStateFlow(false)
        val connected: StateFlow<Boolean> = _connected

        fun getInstance(): AutoTapAccessibilityService? = instance
    }
}
EOF

cat <<'EOF' > app/src/main/java/com/psxautofarm/app/overlay/TargetOverlayView.kt
package com.psxautofarm.app.overlay

import android.content.Context
import android.graphics.Canvas
import android.graphics.Color
import android.graphics.DashPathEffect
import android.graphics.Paint
import android.graphics.RectF
import android.view.View
import com.psxautofarm.app.model.DetectedChest

class TargetOverlayView(context: Context) : View(context) {

    private var activeTarget: DetectedChest? = null
    private var nextTarget: DetectedChest? = null

    private val activePaint = Paint(Paint.ANTI_ALIAS_FLAG).apply {
        color = Color.CYAN
        style = Paint.Style.STROKE
        strokeWidth = 6f
    }

    private val nextPaint = Paint(Paint.ANTI_ALIAS_FLAG).apply {
        color = Color.MAGENTA
        style = Paint.Style.STROKE
        strokeWidth = 5f
        pathEffect = DashPathEffect(floatArrayOf(18f, 12f), 0f)
    }

    private val arrowPaint = Paint(Paint.ANTI_ALIAS_FLAG).apply {
        color = Color.MAGENTA
        style = Paint.Style.STROKE
        strokeWidth = 4f
    }

    private val labelPaint = Paint(Paint.ANTI_ALIAS_FLAG).apply {
        color = Color.WHITE
        textSize = 30f
        isFakeBoldText = true
        setShadowLayer(4f, 0f, 0f, Color.BLACK)
    }

    private val drawRect = RectF()

    fun updateTargets(active: DetectedChest?, next: DetectedChest?) {
        activeTarget = active
        nextTarget = next
        postInvalidate()
    }

    override fun onDraw(canvas: Canvas) {
        super.onDraw(canvas)
        val w = width.toFloat()
        val h = height.toFloat()
        if (w <= 0f || h <= 0f) return

        val active = activeTarget
        val next = nextTarget

        if (active != null) {
            drawRect.set(
                active.boundingBox.left * w,
                active.boundingBox.top * h,
                active.boundingBox.right * w,
                active.boundingBox.bottom * h
            )
            canvas.drawRoundRect(drawRect, 12f, 12f, activePaint)
            canvas.drawText(
                "CEL",
                drawRect.left,
                (drawRect.top - 10f).coerceAtLeast(32f),
                labelPaint
            )
        }

        if (next != null) {
            drawRect.set(
                next.boundingBox.left * w,
                next.boundingBox.top * h,
                next.boundingBox.right * w,
                next.boundingBox.bottom * h
            )
            canvas.drawRoundRect(drawRect, 12f, 12f, nextPaint)
            canvas.drawText(
                "NASTĘPNA",
                drawRect.left,
                (drawRect.top - 10f).coerceAtLeast(32f),
                labelPaint
            )

            if (active != null) {
                canvas.drawLine(
                    active.centerX * w,
                    active.centerY * h,
                    next.centerX * w,
                    next.centerY * h,
                    arrowPaint
                )
            }
        }
    }
}
EOF
