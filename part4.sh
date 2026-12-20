mkdir -p app/src/main/java/com/psxautofarm/app/engine

cat <<'EOF' > app/src/main/java/com/psxautofarm/app/engine/AutoFarmEngine.kt
package com.psxautofarm.app.engine

import android.graphics.Bitmap
import android.graphics.Color
import android.graphics.PointF
import com.psxautofarm.app.capture.ScreenCaptureManager
import com.psxautofarm.app.model.DetectedChest
import com.psxautofarm.app.model.FarmOverlaySnapshot
import com.psxautofarm.app.model.FarmState
import com.psxautofarm.app.prefs.FarmPreferences
import com.psxautofarm.app.service.AutoTapAccessibilityService
import com.psxautofarm.app.vision.ChestDetector
import kotlinx.coroutines.CoroutineScope
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.Job
import kotlinx.coroutines.SupervisorJob
import kotlinx.coroutines.delay
import kotlinx.coroutines.isActive
import kotlinx.coroutines.launch
import kotlin.math.abs
import kotlin.math.hypot

class AutoFarmEngine(
    private val captureManager: ScreenCaptureManager,
    private val detector: ChestDetector,
    private val prefs: FarmPreferences,
    private val onSnapshot: (FarmOverlaySnapshot) -> Unit
) {
    private val scope = CoroutineScope(SupervisorJob() + Dispatchers.Default)
    private var loopJob: Job? = null

    @Volatile
    var isRunning: Boolean = false
        private set

    private var currentState: FarmState = FarmState.IDLE
    private var activeTarget: DetectedChest? = null
    private var targetAcquiredAtMs: Long = 0L
    private var missingFramesCount: Int = 0
    private var emptyScanCount: Int = 0
    private var destroyedCount: Int = 0

    private val recentBlacklisted = mutableListOf<Pair<PointF, Long>>()
    private var prevLumaGrid: IntArray? = null

    fun start() {
        if (isRunning) return
        isRunning = true
        currentState = FarmState.SCANNING
        activeTarget = null
        missingFramesCount = 0
        emptyScanCount = 0
        prevLumaGrid = null
        recentBlacklisted.clear()

        emitSnapshot("Skanowanie ekranu...", null, null)

        loopJob = scope.launch {
            while (isActive && isRunning) {
                val loopStart = System.currentTimeMillis()
                try {
                    tick()
                } catch (_: Throwable) {
                }
                val elapsed = System.currentTimeMillis() - loopStart
                val waitMs = (LOOP_INTERVAL_MS - elapsed).coerceAtLeast(40L)
                delay(waitMs)
            }
        }
    }

    fun stop() {
        isRunning = false
        loopJob?.cancel()
        loopJob = null
        currentState = FarmState.IDLE
        activeTarget = null
        prevLumaGrid = null
        emitSnapshot("Zatrzymano (Zniszczono: $destroyedCount)", null, null)
    }

    private suspend fun tick() {
        val accessibility = AutoTapAccessibilityService.getInstance()
        if (accessibility == null) {
            stop()
            emitSnapshot("Błąd: włącz Ułatwienia dostępu!", null, null)
            return
        }

        captureManager.updateDisplayMetricsIfChanged()
        val bitmap = captureManager.captureLatestBitmap() ?: return

        try {
            val now = System.currentTimeMillis()
            recentBlacklisted.removeAll { now - it.second > BLACKLIST_DURATION_MS }

            val cameraMoved = checkCameraMoved(bitmap)
            val config = prefs.getDetectorConfig()
            val allDetected = detector.detect(bitmap, config)
                .filterNot { candidate -> isBlacklisted(candidate) }

            when (currentState) {
                FarmState.SCANNING -> handleScanning(allDetected, accessibility, now)
                FarmState.MONITORING_DESTRUCTION -> handleMonitoring(allDetected, accessibility, cameraMoved, now)
                FarmState.ROTATING_CAMERA, FarmState.IDLE -> Unit
            }
        } finally {
            bitmap.recycle()
        }
    }

    private suspend fun handleScanning(
        detected: List<DetectedChest>,
        accessibility: AutoTapAccessibilityService,
        now: Long
    ) {
        if (detected.isEmpty()) {
            emptyScanCount++
            emitSnapshot("Szukam skrzynek...", null, null)

            if (prefs.isAutoRotate() && emptyScanCount >= EMPTY_SCANS_BEFORE_ROTATE) {
                emptyScanCount = 0
                currentState = FarmState.ROTATING_CAMERA
                emitSnapshot("Obracam kamerę w poszukiwaniu skrzynki...", null, null)
                accessibility.swipeRotateCamera(
                    captureManager.screenWidthPx,
                    captureManager.screenHeightPx
                )
                delay(300L)
                currentState = FarmState.SCANNING
            }
            return
        }

        emptyScanCount = 0
        val primary = detected.first()
        val next = findNextDistinctChest(primary, detected)
        selectAndTapChest(primary, next, accessibility, now)
    }

    private suspend fun handleMonitoring(
        detected: List<DetectedChest>,
        accessibility: AutoTapAccessibilityService,
        cameraMoved: Boolean,
        now: Long
    ) {
        val tracked = activeTarget ?: run {
            currentState = FarmState.SCANNING
            return
        }

        if (cameraMoved) {
            activeTarget = null
            missingFramesCount = 0
            currentState = FarmState.SCANNING
            handleScanning(detected, accessibility, now)
            return
        }

        val matched = detected.minByOrNull {
            hypot(it.centerX - tracked.centerX, it.centerY - tracked.centerY)
        }?.takeIf {
            hypot(it.centerX - tracked.centerX, it.centerY - tracked.centerY) <= TRACKING_RADIUS
        }

        if (matched != null) {
            activeTarget = matched
            missingFramesCount = 0
            val next = findNextDistinctChest(matched, detected)

            if (now - targetAcquiredAtMs >= MAX_CHEST_TIMEOUT_MS) {
                recentBlacklisted.add(PointF(matched.centerX, matched.centerY) to now)
                activeTarget = null
                if (next != null) {
                    selectAndTapChest(next, findNextDistinctChest(next, detected), accessibility, now)
                } else {
                    currentState = FarmState.SCANNING
                    emitSnapshot("Limit czasu celu – szukam nowej...", null, null)
                }
                return
            }

            val status = if (next != null) {
                "Niszczenie... (Następna gotowa) | Zniszczono: $destroyedCount"
            } else {
                "Niszczenie skrzynki... | Zniszczono: $destroyedCount"
            }
            emitSnapshot(status, matched, next)
        } else {
            missingFramesCount++
            val next = detected.firstOrNull()
            emitSnapshot("Weryfikacja zniszczenia ($missingFramesCount/$MISSING_FRAMES_TO_DESTROY)...", tracked, next)

            if (missingFramesCount >= MISSING_FRAMES_TO_DESTROY) {
                destroyedCount++
                activeTarget = null
                missingFramesCount = 0

                if (next != null) {
                    val afterNext = findNextDistinctChest(next, detected)
                    selectAndTapChest(next, afterNext, accessibility, now)
                } else {
                    currentState = FarmState.SCANNING
                    emitSnapshot("Skrzynka zniszczona! Skanowanie...", null, null)
                }
            }
        }
    }

    private suspend fun selectAndTapChest(
        target: DetectedChest,
        next: DetectedChest?,
        accessibility: AutoTapAccessibilityService,
        now: Long
    ) {
        activeTarget = target
        targetAcquiredAtMs = now
        missingFramesCount = 0
        currentState = FarmState.MONITORING_DESTRUCTION

        emitSnapshot("Kliknięcie skrzynki... | Zniszczono: $destroyedCount", target, next)

        accessibility.tapNormalized(
            target.centerX,
            target.centerY,
            captureManager.screenWidthPx,
            captureManager.screenHeightPx
        )
    }

    private fun findNextDistinctChest(
        primary: DetectedChest,
        all: List<DetectedChest>
    ): DetectedChest? {
        return all.firstOrNull { candidate ->
            hypot(candidate.centerX - primary.centerX, candidate.centerY - primary.centerY) > 0.10f
        }
    }

    private fun isBlacklisted(chest: DetectedChest): Boolean {
        return recentBlacklisted.any { (pt, _) ->
            hypot(chest.centerX - pt.x, chest.centerY - pt.y) < 0.08f
        }
    }

    private fun checkCameraMoved(bitmap: Bitmap): Boolean {
        val cols = 16
        val rows = 9
        val current = IntArray(cols * rows)
        for (r in 0 until rows) {
            val py = ((r + 0.5f) / rows * bitmap.height).toInt().coerceIn(0, bitmap.height - 1)
            for (c in 0 until cols) {
                val px = ((c + 0.5f) / cols * bitmap.width).toInt().coerceIn(0, bitmap.width - 1)
                val p = bitmap.getPixel(px, py)
                val luma = (Color.red(p) * 30 + Color.green(p) * 59 + Color.blue(p) * 11) / 100
                current[r * cols + c] = luma
            }
        }

        val previous = prevLumaGrid
        prevLumaGrid = current
        if (previous == null) return false

        var diffSum = 0L
        for (i in current.indices) {
            diffSum += abs(current[i] - previous[i])
        }
        val mad = diffSum.toFloat() / current.size
        return mad > CAMERA_MOVE_MAD_THRESHOLD
    }

    private fun emitSnapshot(
        status: String,
        active: DetectedChest?,
        next: DetectedChest?
    ) {
        onSnapshot(
            FarmOverlaySnapshot(
                state = currentState,
                statusText = status,
                activeTarget = active,
                nextTarget = next,
                destroyedCount = destroyedCount
            )
        )
    }

    companion object {
        private const val LOOP_INTERVAL_MS = 200L
        private const val TRACKING_RADIUS = 0.14f
        private const val MISSING_FRAMES_TO_DESTROY = 4
        private const val EMPTY_SCANS_BEFORE_ROTATE = 6
        private const val MAX_CHEST_TIMEOUT_MS = 15_000L
        private const val BLACKLIST_DURATION_MS = 5_000L
        private const val CAMERA_MOVE_MAD_THRESHOLD = 28f
    }
}
EOF
