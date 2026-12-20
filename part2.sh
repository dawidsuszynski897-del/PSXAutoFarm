mkdir -p app/src/main/java/com/psxautofarm/app/{prefs,vision}

cat <<'EOF' > app/src/main/java/com/psxautofarm/app/prefs/FarmPreferences.kt
package com.psxautofarm.app.prefs

import android.content.Context
import com.psxautofarm.app.model.DetectorConfig
import com.psxautofarm.app.model.HsvProfile

class FarmPreferences(context: Context) {

    private val prefs = context.getSharedPreferences("psx_auto_farm_prefs", Context.MODE_PRIVATE)

    fun saveProfile(profile: HsvProfile) {
        prefs.edit()
            .putString(KEY_NAME, profile.name)
            .putFloat(KEY_HUE, profile.hue)
            .putFloat(KEY_SAT, profile.saturation)
            .putFloat(KEY_VAL, profile.value)
            .putFloat(KEY_HUE_TOL, profile.hueTolerance)
            .putFloat(KEY_SAT_TOL, profile.satTolerance)
            .putFloat(KEY_VAL_TOL, profile.valTolerance)
            .apply()
    }

    fun getProfile(): HsvProfile {
        return HsvProfile(
            name = prefs.getString(KEY_NAME, "Brązowo-złota (Classic)") ?: "Brązowo-złota (Classic)",
            hue = prefs.getFloat(KEY_HUE, 34f),
            saturation = prefs.getFloat(KEY_SAT, 0.72f),
            value = prefs.getFloat(KEY_VAL, 0.78f),
            hueTolerance = prefs.getFloat(KEY_HUE_TOL, 18f),
            satTolerance = prefs.getFloat(KEY_SAT_TOL, 0.28f),
            valTolerance = prefs.getFloat(KEY_VAL_TOL, 0.32f)
        )
    }

    fun setExcludeHud(exclude: Boolean) {
        prefs.edit().putBoolean(KEY_EXCLUDE_HUD, exclude).apply()
    }

    fun isExcludeHud(): Boolean = prefs.getBoolean(KEY_EXCLUDE_HUD, true)

    fun setAutoRotate(enabled: Boolean) {
        prefs.edit().putBoolean(KEY_AUTO_ROTATE, enabled).apply()
    }

    fun isAutoRotate(): Boolean = prefs.getBoolean(KEY_AUTO_ROTATE, false)

    fun getDetectorConfig(): DetectorConfig {
        return DetectorConfig(
            profile = getProfile(),
            excludeRobloxHud = isExcludeHud()
        )
    }

    companion object {
        private const val KEY_NAME = "profile_name"
        private const val KEY_HUE = "profile_hue"
        private const val KEY_SAT = "profile_sat"
        private const val KEY_VAL = "profile_val"
        private const val KEY_HUE_TOL = "profile_hue_tol"
        private const val KEY_SAT_TOL = "profile_sat_tol"
        private const val KEY_VAL_TOL = "profile_val_tol"
        private const val KEY_EXCLUDE_HUD = "exclude_hud"
        private const val KEY_AUTO_ROTATE = "auto_rotate"

        val PRESET_CLASSIC = HsvProfile("Brązowo-złota (Classic)", hue = 34f, saturation = 0.72f, value = 0.78f)
        val PRESET_GOLD = HsvProfile("Złota skrzynka", hue = 46f, saturation = 0.85f, value = 0.92f)
        val PRESET_BLUE = HsvProfile("Niebieska / Diamentowa", hue = 205f, saturation = 0.78f, value = 0.85f)
    }
}
EOF

cat <<'EOF' > app/src/main/java/com/psxautofarm/app/vision/ChestDetector.kt
package com.psxautofarm.app.vision

import android.graphics.Bitmap
import android.graphics.Color
import android.graphics.RectF
import com.psxautofarm.app.model.DetectedChest
import com.psxautofarm.app.model.DetectorConfig
import com.psxautofarm.app.model.HsvProfile
import kotlin.math.abs
import kotlin.math.atan2
import kotlin.math.cos
import kotlin.math.hypot
import kotlin.math.max
import kotlin.math.min
import kotlin.math.sin

interface ChestDetector {
    fun detect(bitmap: Bitmap, config: DetectorConfig): List<DetectedChest>
    fun calibrateFromPoint(
        bitmap: Bitmap,
        normX: Float,
        normY: Float,
        currentConfig: DetectorConfig
    ): HsvProfile?
}

class HsvClusterChestDetector : ChestDetector {

    private val gridCols = 80
    private val gridRows = 45

    private val hudExclusions = listOf(
        RectF(0.00f, 0.00f, 0.16f, 0.20f),
        RectF(0.78f, 0.00f, 1.00f, 0.44f),
        RectF(0.00f, 0.56f, 0.23f, 1.00f),
        RectF(0.28f, 0.82f, 0.72f, 1.00f),
        RectF(0.78f, 0.56f, 1.00f, 1.00f)
    )

    override fun detect(bitmap: Bitmap, config: DetectorConfig): List<DetectedChest> {
        val width = bitmap.width
        val height = bitmap.height
        if (width < gridCols || height < gridRows) return emptyList()

        val mask = BooleanArray(gridCols * gridRows)
        val visited = BooleanArray(gridCols * gridRows)
        val hsv = FloatArray(3)
        val profile = config.profile

        for (gy in 0 until gridRows) {
            val ny = (gy + 0.5f) / gridRows
            val py = (ny * height).toInt().coerceIn(0, height - 1)

            for (gx in 0 until gridCols) {
                val nx = (gx + 0.5f) / gridCols
                if (config.excludeRobloxHud && isInsideHud(nx, ny)) continue

                val px = (nx * width).toInt().coerceIn(0, width - 1)
                val pixel = bitmap.getPixel(px, py)
                Color.colorToHSV(pixel, hsv)

                if (isOverlayMarkerColor(hsv, profile)) continue

                if (matchesProfile(hsv, profile)) {
                    mask[gy * gridCols + gx] = true
                }
            }
        }

        val results = mutableListOf<DetectedChest>()
        val queue = IntArray(gridCols * gridRows)
        val maxCells = (gridCols * gridRows * config.maxClusterFraction).toInt()

        for (startIdx in mask.indices) {
            if (!mask[startIdx] || visited[startIdx]) continue

            var head = 0
            var tail = 0
            queue[tail++] = startIdx
            visited[startIdx] = true

            var minGx = gridCols
            var maxGx = -1
            var minGy = gridRows
            var maxGy = -1
            var sumGx = 0
            var sumGy = 0
            var count = 0

            while (head < tail) {
                val idx = queue[head++]
                val cx = idx % gridCols
                val cy = idx / gridCols

                count++
                sumGx += cx
                sumGy += cy
                if (cx < minGx) minGx = cx
                if (cx > maxGx) maxGx = cx
                if (cy < minGy) minGy = cy
                if (cy > maxGy) maxGy = cy

                for (dy in -1..1) {
                    for (dx in -1..1) {
                        if (dx == 0 && dy == 0) continue
                        val nx = cx + dx
                        val ny = cy + dy
                        if (nx in 0 until gridCols && ny in 0 until gridRows) {
                            val nIdx = ny * gridCols + nx
                            if (mask[nIdx] && !visited[nIdx]) {
                                visited[nIdx] = true
                                queue[tail++] = nIdx
                            }
                        }
                    }
                }
            }

            if (count in config.minClusterCells..maxCells) {
                val left = minGx.toFloat() / gridCols
                val top = minGy.toFloat() / gridRows
                val right = (maxGx + 1).toFloat() / gridCols
                val bottom = (maxGy + 1).toFloat() / gridRows

                val boxW = right - left
                val boxH = bottom - top
                val aspect = max(boxW, boxH) / max(0.001f, min(boxW, boxH))
                if (aspect > 4.5f) continue

                val centerX = (sumGx.toFloat() / count + 0.5f) / gridCols
                val centerY = (sumGy.toFloat() / count + 0.5f) / gridRows

                val distFromCenter = hypot(centerX - 0.5f, centerY - 0.5f)
                val score = count.toFloat() * (1.4f - distFromCenter)

                results.add(
                    DetectedChest(
                        boundingBox = RectF(left, top, right, bottom),
                        centerX = centerX,
                        centerY = centerY,
                        cellCount = count,
                        score = score
                    )
                )
            }
        }

        return results.sortedByDescending { it.score }
    }

    override fun calibrateFromPoint(
        bitmap: Bitmap,
        normX: Float,
        normY: Float,
        currentConfig: DetectorConfig
    ): HsvProfile? {
        val cx = (normX * bitmap.width).toInt().coerceIn(0, bitmap.width - 1)
        val cy = (normY * bitmap.height).toInt().coerceIn(0, bitmap.height - 1)
        val radius = 5

        var sumCos = 0.0
        var sumSin = 0.0
        var sumSat = 0.0
        var sumVal = 0.0
        var samples = 0
        val hsv = FloatArray(3)

        for (dy in -radius..radius) {
            for (dx in -radius..radius) {
                val px = (cx + dx).coerceIn(0, bitmap.width - 1)
                val py = (cy + dy).coerceIn(0, bitmap.height - 1)
                Color.colorToHSV(bitmap.getPixel(px, py), hsv)

                if (hsv[2] < 0.08f) continue

                val rad = Math.toRadians(hsv[0].toDouble())
                sumCos += cos(rad)
                sumSin += sin(rad)
                sumSat += hsv[1]
                sumVal += hsv[2]
                samples++
            }
        }

        if (samples == 0) return null

        var meanHue = Math.toDegrees(atan2(sumSin, sumCos)).toFloat()
        if (meanHue < 0f) meanHue += 360f

        val meanSat = (sumSat / samples).toFloat().coerceIn(0f, 1f)
        val meanVal = (sumVal / samples).toFloat().coerceIn(0f, 1f)

        return currentConfig.profile.copy(
            name = "Skalibrowana (Pipeta)",
            hue = meanHue,
            saturation = meanSat,
            value = meanVal
        )
    }

    private fun isInsideHud(nx: Float, ny: Float): Boolean {
        for (rect in hudExclusions) {
            if (rect.contains(nx, ny)) return true
        }
        return false
    }

    private fun matchesProfile(hsv: FloatArray, profile: HsvProfile): Boolean {
        val rawHueDiff = abs(hsv[0] - profile.hue)
        val hueDiff = min(rawHueDiff, 360f - rawHueDiff)
        val satDiff = abs(hsv[1] - profile.saturation)
        val valDiff = abs(hsv[2] - profile.value)

        return hueDiff <= profile.hueTolerance &&
            satDiff <= profile.satTolerance &&
            valDiff <= profile.valTolerance
    }

    private fun isOverlayMarkerColor(hsv: FloatArray, profile: HsvProfile): Boolean {
        val isCyan = abs(hsv[0] - 180f) < 6f && hsv[1] > 0.92f && hsv[2] > 0.92f
        val isMagenta = abs(hsv[0] - 300f) < 6f && hsv[1] > 0.92f && hsv[2] > 0.92f
        if (!isCyan && !isMagenta) return false

        val profileNearCyan = abs(profile.hue - 180f) < 12f
        val profileNearMagenta = abs(profile.hue - 300f) < 12f
        return !(profileNearCyan || profileNearMagenta)
    }
}
EOF
