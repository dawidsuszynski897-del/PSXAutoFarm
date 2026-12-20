mkdir -p app/src/main/java/com/psxautofarm/app/service

cat <<'EOF' > app/src/main/java/com/psxautofarm/app/service/FloatingControlService.kt
package com.psxautofarm.app.service

import android.annotation.SuppressLint
import android.app.Activity
import android.app.Notification
import android.app.NotificationChannel
import android.app.NotificationManager
import android.app.PendingIntent
import android.app.Service
import android.content.Context
import android.content.Intent
import android.content.pm.ServiceInfo
import android.content.res.Configuration
import android.graphics.Color
import android.graphics.PixelFormat
import android.os.Build
import android.os.Handler
import android.os.IBinder
import android.os.Looper
import android.view.Gravity
import android.view.LayoutInflater
import android.view.MotionEvent
import android.view.View
import android.view.ViewConfiguration
import android.view.WindowManager
import android.widget.Button
import android.widget.CheckBox
import android.widget.LinearLayout
import android.widget.TextView
import android.widget.Toast
import androidx.core.app.NotificationCompat
import com.psxautofarm.app.R
import com.psxautofarm.app.capture.ScreenCaptureManager
import com.psxautofarm.app.engine.AutoFarmEngine
import com.psxautofarm.app.overlay.TargetOverlayView
import com.psxautofarm.app.prefs.FarmPreferences
import com.psxautofarm.app.ui.MainActivity
import com.psxautofarm.app.vision.HsvClusterChestDetector
import kotlin.math.abs

class FloatingControlService : Service() {

    private lateinit var windowManager: WindowManager
    private lateinit var prefs: FarmPreferences
    private lateinit var captureManager: ScreenCaptureManager
    private lateinit var detector: HsvClusterChestDetector
    private lateinit var farmEngine: AutoFarmEngine

    private var targetOverlayView: TargetOverlayView? = null
    private var floatingView: View? = null
    private var calibrationView: View? = null

    private lateinit var tvStatus: TextView
    private lateinit var cbAutoRotate: CheckBox
    private lateinit var floatingParams: WindowManager.LayoutParams

    private val mainHandler = Handler(Looper.getMainLooper())

    override fun onCreate() {
        super.onCreate()
        windowManager = getSystemService(Context.WINDOW_SERVICE) as WindowManager
        prefs = FarmPreferences(this)
        detector = HsvClusterChestDetector()

        captureManager = ScreenCaptureManager(this) {
            mainHandler.post {
                Toast.makeText(this, "Przechwytywanie ekranu zostało zakończone", Toast.LENGTH_SHORT).show()
                stopSelfCleanly()
            }
        }

        farmEngine = AutoFarmEngine(captureManager, detector, prefs) { snapshot ->
            mainHandler.post {
                if (::tvStatus.isInitialized) {
                    tvStatus.text = snapshot.statusText
                }
                targetOverlayView?.updateTargets(snapshot.activeTarget, snapshot.nextTarget)
            }
        }

        createNotificationChannel()
    }

    override fun onStartCommand(intent: Intent?, flags: Int, startId: Int): Int {
        when (intent?.action) {
            ACTION_STOP_FARM -> {
                farmEngine.stop()
                return START_NOT_STICKY
            }
            ACTION_CLOSE_SERVICE -> {
                stopSelfCleanly()
                return START_NOT_STICKY
            }
        }

        val notification = buildNotification()
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.Q) {
            startForeground(
                NOTIFICATION_ID,
                notification,
                ServiceInfo.FOREGROUND_SERVICE_TYPE_MEDIA_PROJECTION
            )
        } else {
            startForeground(NOTIFICATION_ID, notification)
        }

        val resultCode = intent?.getIntExtra(EXTRA_RESULT_CODE, Activity.RESULT_CANCELED)
            ?: Activity.RESULT_CANCELED
        val resultData: Intent? = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.TIRAMISU) {
            intent?.getParcelableExtra(EXTRA_RESULT_DATA, Intent::class.java)
        } else {
            @Suppress("DEPRECATION")
            intent?.getParcelableExtra(EXTRA_RESULT_DATA)
        }

        if (resultCode == Activity.RESULT_OK && resultData != null) {
            captureManager.start(resultCode, resultData)
            if (targetOverlayView == null) addTargetOverlay()
            if (floatingView == null) addFloatingPanel()
        } else {
            stopSelfCleanly()
        }

        return START_NOT_STICKY
    }

    override fun onConfigurationChanged(newConfig: Configuration) {
        super.onConfigurationChanged(newConfig)
        captureManager.updateDisplayMetricsIfChanged()
    }

    override fun onBind(intent: Intent?): IBinder? = null

    override fun onDestroy() {
        super.onDestroy()
        cleanupViewsAndEngine()
    }

    private fun addTargetOverlay() {
        val view = TargetOverlayView(this)
        val params = WindowManager.LayoutParams(
            WindowManager.LayoutParams.MATCH_PARENT,
            WindowManager.LayoutParams.MATCH_PARENT,
            WindowManager.LayoutParams.TYPE_APPLICATION_OVERLAY,
            WindowManager.LayoutParams.FLAG_NOT_FOCUSABLE or
                WindowManager.LayoutParams.FLAG_NOT_TOUCHABLE or
                WindowManager.LayoutParams.FLAG_LAYOUT_IN_SCREEN or
                WindowManager.LayoutParams.FLAG_LAYOUT_NO_LIMITS,
            PixelFormat.TRANSLUCENT
        ).apply {
            if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.P) {
                layoutInDisplayCutoutMode =
                    WindowManager.LayoutParams.LAYOUT_IN_DISPLAY_CUTOUT_MODE_SHORT_EDGES
            }
        }
        targetOverlayView = view
        windowManager.addView(view, params)
    }

    @SuppressLint("ClickableViewAccessibility", "InflateParams")
    private fun addFloatingPanel() {
        val view = LayoutInflater.from(this).inflate(R.layout.layout_floating_panel, null)
        floatingView = view

        floatingParams = WindowManager.LayoutParams(
            WindowManager.LayoutParams.WRAP_CONTENT,
            WindowManager.LayoutParams.WRAP_CONTENT,
            WindowManager.LayoutParams.TYPE_APPLICATION_OVERLAY,
            WindowManager.LayoutParams.FLAG_NOT_FOCUSABLE,
            PixelFormat.TRANSLUCENT
        ).apply {
            gravity = Gravity.TOP or Gravity.START
            x = 40
            y = 140
        }

        tvStatus = view.findViewById(R.id.tvStatus)
        val btnStart = view.findViewById<Button>(R.id.btnStart)
        val btnStop = view.findViewById<Button>(R.id.btnStop)
        val btnCalibrate = view.findViewById<Button>(R.id.btnCalibrate)
        val btnClose = view.findViewById<Button>(R.id.btnClose)
        val dragHandle = view.findViewById<View>(R.id.dragHandle)
        cbAutoRotate = view.findViewById(R.id.cbAutoRotate)
        cbAutoRotate.isChecked = prefs.isAutoRotate()

        cbAutoRotate.setOnCheckedChangeListener { _, isChecked ->
            prefs.setAutoRotate(isChecked)
        }

        btnStart.setOnClickListener {
            if (AutoTapAccessibilityService.getInstance() == null) {
                tvStatus.text = "Włącz Ułatwienia dostępu!"
                Toast.makeText(
                    this,
                    "Najpierw włącz PSX Auto Farm w Ułatwieniach dostępu!",
                    Toast.LENGTH_LONG
                ).show()
                return@setOnClickListener
            }
            farmEngine.start()
        }

        btnStop.setOnClickListener {
            farmEngine.stop()
        }

        btnCalibrate.setOnClickListener {
            startCalibrationPicker()
        }

        btnClose.setOnClickListener {
            stopSelfCleanly()
        }

        setupDraggable(dragHandle, view)
        windowManager.addView(view, floatingParams)
    }

    @SuppressLint("ClickableViewAccessibility")
    private fun setupDraggable(handle: View, rootView: View) {
        val touchSlop = ViewConfiguration.get(this).scaledTouchSlop
        var initialX = 0
        var initialY = 0
        var initialTouchX = 0f
        var initialTouchY = 0f
        var dragging = false

        handle.setOnTouchListener { _, event ->
            when (event.actionMasked) {
                MotionEvent.ACTION_DOWN -> {
                    initialX = floatingParams.x
                    initialY = floatingParams.y
                    initialTouchX = event.rawX
                    initialTouchY = event.rawY
                    dragging = false
                    true
                }
                MotionEvent.ACTION_MOVE -> {
                    val dx = (event.rawX - initialTouchX).toInt()
                    val dy = (event.rawY - initialTouchY).toInt()
                    if (abs(dx) > touchSlop || abs(dy) > touchSlop) {
                        dragging = true
                    }
                    if (dragging) {
                        floatingParams.x = initialX + dx
                        floatingParams.y = initialY + dy
                        windowManager.updateViewLayout(rootView, floatingParams)
                    }
                    true
                }
                else -> false
            }
        }
    }

    @SuppressLint("ClickableViewAccessibility")
    private fun startCalibrationPicker() {
        if (calibrationView != null) return
        if (farmEngine.isRunning) {
            farmEngine.stop()
        }

        val container = LinearLayout(this).apply {
            orientation = LinearLayout.VERTICAL
            setBackgroundColor(Color.argb(45, 0, 188, 212))
            gravity = Gravity.TOP or Gravity.CENTER_HORIZONTAL
            setPadding(24, 60, 24, 24)
        }

        val banner = TextView(this).apply {
            text = "DOTKNIJ SKRZYNKI NA EKRANIE, ABY POBRAĆ JEJ KOLOR (lub dotknij tutaj aby anulować)"
            setTextColor(Color.WHITE)
            setBackgroundColor(Color.argb(210, 15, 23, 42))
            setPadding(28, 18, 28, 18)
            textSize = 13f
        }
        container.addView(banner)

        banner.setOnClickListener {
            removeCalibrationView()
            tvStatus.text = "Anulowano kalibrację"
        }

        container.setOnTouchListener { _, event ->
            if (event.actionMasked == MotionEvent.ACTION_UP) {
                captureManager.updateDisplayMetricsIfChanged()
                val normX = (event.rawX / captureManager.screenWidthPx).coerceIn(0f, 1f)
                val normY = (event.rawY / captureManager.screenHeightPx).coerceIn(0f, 1f)

                removeCalibrationView()
                mainHandler.postDelayed({
                    val bmp = captureManager.captureLatestBitmap()
                    if (bmp != null) {
                        val updated = try {
                            detector.calibrateFromPoint(bmp, normX, normY, prefs.getDetectorConfig())
                        } finally {
                            bmp.recycle()
                        }
                        if (updated != null) {
                            prefs.saveProfile(updated)
                            tvStatus.text = "Skalibrowano! H=${updated.hue.toInt()}°"
                            Toast.makeText(
                                this,
                                "Pobrano kolor skrzynki (Hue: ${updated.hue.toInt()}°)",
                                Toast.LENGTH_SHORT
                            ).show()
                        } else {
                            tvStatus.text = "Błąd próbki – spróbuj ponownie"
                        }
                    } else {
                        tvStatus.text = "Brak klatki ekranu"
                    }
                }, 90L)
                true
            } else {
                true
            }
        }

        val params = WindowManager.LayoutParams(
            WindowManager.LayoutParams.MATCH_PARENT,
            WindowManager.LayoutParams.MATCH_PARENT,
            WindowManager.LayoutParams.TYPE_APPLICATION_OVERLAY,
            WindowManager.LayoutParams.FLAG_NOT_FOCUSABLE or
                WindowManager.LayoutParams.FLAG_LAYOUT_IN_SCREEN or
                WindowManager.LayoutParams.FLAG_LAYOUT_NO_LIMITS,
            PixelFormat.TRANSLUCENT
        ).apply {
            if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.P) {
                layoutInDisplayCutoutMode =
                    WindowManager.LayoutParams.LAYOUT_IN_DISPLAY_CUTOUT_MODE_SHORT_EDGES
            }
        }

        calibrationView = container
        windowManager.addView(container, params)
    }

    private fun removeCalibrationView() {
        calibrationView?.let {
            if (it.isAttachedToWindow) {
                windowManager.removeView(it)
            }
        }
        calibrationView = null
    }

    private fun cleanupViewsAndEngine() {
        farmEngine.stop()
        captureManager.release()
        removeCalibrationView()
        floatingView?.let {
            if (it.isAttachedToWindow) windowManager.removeView(it)
        }
        floatingView = null
        targetOverlayView?.let {
            if (it.isAttachedToWindow) windowManager.removeView(it)
        }
        targetOverlayView = null
    }

    private fun stopSelfCleanly() {
        cleanupViewsAndEngine()
        stopForeground(STOP_FOREGROUND_REMOVE)
        stopSelf()
    }

    private fun createNotificationChannel() {
        val channel = NotificationChannel(
            CHANNEL_ID,
            "PSX Auto Farm",
            NotificationManager.IMPORTANCE_LOW
        ).apply {
            description = "Powiadomienie aktywnego przechwytywania i panelu nakładki"
        }
        val manager = getSystemService(NotificationManager::class.java)
        manager.createNotificationChannel(channel)
    }

    private fun buildNotification(): Notification {
        val openAppIntent = PendingIntent.getActivity(
            this,
            0,
            Intent(this, MainActivity::class.java),
            PendingIntent.FLAG_IMMUTABLE
        )

        val stopFarmIntent = PendingIntent.getService(
            this,
            1,
            Intent(this, FloatingControlService::class.java).apply { action = ACTION_STOP_FARM },
            PendingIntent.FLAG_IMMUTABLE
        )

        val closeIntent = PendingIntent.getService(
            this,
            2,
            Intent(this, FloatingControlService::class.java).apply { action = ACTION_CLOSE_SERVICE },
            PendingIntent.FLAG_IMMUTABLE
        )

        return NotificationCompat.Builder(this, CHANNEL_ID)
            .setContentTitle("PSX Auto Farm aktywny")
            .setContentText("Pływający panel sterowania działa nad grą")
            .setSmallIcon(R.drawable.ic_app_logo)
            .setContentIntent(openAppIntent)
            .addAction(0, "STOP", stopFarmIntent)
            .addAction(0, "Zamknij okno", closeIntent)
            .setOngoing(true)
            .build()
    }

    companion object {
        const val EXTRA_RESULT_CODE = "extra_result_code"
        const val EXTRA_RESULT_DATA = "extra_result_data"
        const val ACTION_STOP_FARM = "com.psxautofarm.action.STOP_FARM"
        const val ACTION_CLOSE_SERVICE = "com.psxautofarm.action.CLOSE_SERVICE"
        private const val CHANNEL_ID = "psx_autofarm_channel"
        private const val NOTIFICATION_ID = 1001
    }
}
EOF
