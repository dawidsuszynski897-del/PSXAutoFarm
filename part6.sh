mkdir -p app/src/main/java/com/psxautofarm/app/ui

cat <<'EOF' > app/src/main/java/com/psxautofarm/app/ui/MainActivity.kt
package com.psxautofarm.app.ui

import android.Manifest
import android.app.Activity
import android.content.Context
import android.content.Intent
import android.content.pm.PackageManager
import android.media.projection.MediaProjectionManager
import android.net.Uri
import android.os.Build
import android.os.Bundle
import android.provider.Settings
import android.widget.SeekBar
import android.widget.Toast
import androidx.activity.result.contract.ActivityResultContracts
import androidx.appcompat.app.AppCompatActivity
import androidx.core.content.ContextCompat
import androidx.lifecycle.lifecycleScope
import com.psxautofarm.app.R
import com.psxautofarm.app.databinding.ActivityMainBinding
import com.psxautofarm.app.prefs.FarmPreferences
import com.psxautofarm.app.service.AutoTapAccessibilityService
import com.psxautofarm.app.service.FloatingControlService
import kotlinx.coroutines.flow.collectLatest
import kotlinx.coroutines.launch

class MainActivity : AppCompatActivity() {

    private lateinit var binding: ActivityMainBinding
    private lateinit var prefs: FarmPreferences

    private val notificationLauncher = registerForActivityResult(
        ActivityResultContracts.RequestPermission()
    ) {
        refreshPermissionStatuses()
    }

    private val mediaProjectionLauncher = registerForActivityResult(
        ActivityResultContracts.StartActivityForResult()
    ) { result ->
        if (result.resultCode == Activity.RESULT_OK && result.data != null) {
            val serviceIntent = Intent(this, FloatingControlService::class.java).apply {
                putExtra(FloatingControlService.EXTRA_RESULT_CODE, result.resultCode)
                putExtra(FloatingControlService.EXTRA_RESULT_DATA, result.data)
            }
            ContextCompat.startForegroundService(this, serviceIntent)
            Toast.makeText(
                this,
                "Panel uruchomiony! Możesz przełączyć się do gry Roblox.",
                Toast.LENGTH_LONG
            ).show()
        } else {
            Toast.makeText(
                this,
                "Odmówiono zgody na przechwytywanie ekranu",
                Toast.LENGTH_SHORT
            ).show()
        }
    }

    override fun onCreate(savedInstanceState: Bundle?) {
        super.onCreate(savedInstanceState)
        binding = ActivityMainBinding.inflate(layoutInflater)
        setContentView(binding.root)

        prefs = FarmPreferences(this)
        setupUi()
        observeAccessibilityState()
    }

    override fun onResume() {
        super.onResume()
        refreshPermissionStatuses()
        refreshProfileUi()
    }

    private fun setupUi() {
        binding.btnGrantOverlay.setOnClickListener {
            val intent = Intent(
                Settings.ACTION_MANAGE_OVERLAY_PERMISSION,
                Uri.parse("package:$packageName")
            )
            startActivity(intent)
        }

        binding.btnOpenAccessibility.setOnClickListener {
            startActivity(Intent(Settings.ACTION_ACCESSIBILITY_SETTINGS))
        }

        binding.btnGrantNotification.setOnClickListener {
            if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.TIRAMISU) {
                notificationLauncher.launch(Manifest.permission.POST_NOTIFICATIONS)
            }
        }

        binding.btnPresetClassic.setOnClickListener {
            val p = prefs.getProfile().copy(
                name = FarmPreferences.PRESET_CLASSIC.name,
                hue = FarmPreferences.PRESET_CLASSIC.hue,
                saturation = FarmPreferences.PRESET_CLASSIC.saturation,
                value = FarmPreferences.PRESET_CLASSIC.value
            )
            prefs.saveProfile(p)
            refreshProfileUi()
        }

        binding.btnPresetGold.setOnClickListener {
            val p = prefs.getProfile().copy(
                name = FarmPreferences.PRESET_GOLD.name,
                hue = FarmPreferences.PRESET_GOLD.hue,
                saturation = FarmPreferences.PRESET_GOLD.saturation,
                value = FarmPreferences.PRESET_GOLD.value
            )
            prefs.saveProfile(p)
            refreshProfileUi()
        }

        binding.btnPresetBlue.setOnClickListener {
            val p = prefs.getProfile().copy(
                name = FarmPreferences.PRESET_BLUE.name,
                hue = FarmPreferences.PRESET_BLUE.hue,
                saturation = FarmPreferences.PRESET_BLUE.saturation,
                value = FarmPreferences.PRESET_BLUE.value
            )
            prefs.saveProfile(p)
            refreshProfileUi()
        }

        val seekListener = object : SeekBar.OnSeekBarChangeListener {
            override fun onProgressChanged(seekBar: SeekBar?, progress: Int, fromUser: Boolean) {
                if (!fromUser) return
                val current = prefs.getProfile()
                val updated = when (seekBar?.id) {
                    R.id.seekHueTol -> current.copy(hueTolerance = progress.coerceAtLeast(5).toFloat())
                    R.id.seekSatTol -> current.copy(satTolerance = progress.coerceAtLeast(10) / 100f)
                    R.id.seekValTol -> current.copy(valTolerance = progress.coerceAtLeast(10) / 100f)
                    else -> current
                }
                prefs.saveProfile(updated)
                refreshProfileUi()
            }

            override fun onStartTrackingTouch(seekBar: SeekBar?) = Unit
            override fun onStopTrackingTouch(seekBar: SeekBar?) = Unit
        }

        binding.seekHueTol.setOnSeekBarChangeListener(seekListener)
        binding.seekSatTol.setOnSeekBarChangeListener(seekListener)
        binding.seekValTol.setOnSeekBarChangeListener(seekListener)

        binding.switchExcludeHud.isChecked = prefs.isExcludeHud()
        binding.switchExcludeHud.setOnCheckedChangeListener { _, checked ->
            prefs.setExcludeHud(checked)
        }

        binding.switchAutoRotate.isChecked = prefs.isAutoRotate()
        binding.switchAutoRotate.setOnCheckedChangeListener { _, checked ->
            prefs.setAutoRotate(checked)
        }

        binding.btnLaunchOverlay.setOnClickListener {
            if (!Settings.canDrawOverlays(this)) {
                Toast.makeText(this, "Najpierw włącz uprawnienie nakładki ekranowej", Toast.LENGTH_SHORT).show()
                return@setOnClickListener
            }
            if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.TIRAMISU &&
                ContextCompat.checkSelfPermission(this, Manifest.permission.POST_NOTIFICATIONS)
                != PackageManager.PERMISSION_GRANTED
            ) {
                Toast.makeText(this, "Najpierw zezwól na powiadomienia", Toast.LENGTH_SHORT).show()
                return@setOnClickListener
            }
            val projectionManager =
                getSystemService(Context.MEDIA_PROJECTION_SERVICE) as MediaProjectionManager
            mediaProjectionLauncher.launch(projectionManager.createScreenCaptureIntent())
        }
    }

    private fun observeAccessibilityState() {
        lifecycleScope.launch {
            AutoTapAccessibilityService.connected.collectLatest {
                refreshPermissionStatuses()
            }
        }
    }

    private fun refreshPermissionStatuses() {
        val overlayOk = Settings.canDrawOverlays(this)
        binding.tvOverlayStatus.text = if (overlayOk) {
            "Nakładka ekranowa: WŁĄCZONA ✓"
        } else {
            "Nakładka ekranowa: WYŁĄCZONA ✗"
        }
        binding.tvOverlayStatus.setTextColor(
            ContextCompat.getColor(this, if (overlayOk) R.color.status_ok else R.color.status_warn)
        )

        val accOk = AutoTapAccessibilityService.getInstance() != null
        binding.tvAccessibilityStatus.text = if (accOk) {
            "Usługa ułatwień dostępu: AKTYWNA ✓"
        } else {
            "Usługa ułatwień dostępu: NIEAKTYWNA ✗"
        }
        binding.tvAccessibilityStatus.setTextColor(
            ContextCompat.getColor(this, if (accOk) R.color.status_ok else R.color.status_warn)
        )

        val notifOk = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.TIRAMISU) {
            ContextCompat.checkSelfPermission(this, Manifest.permission.POST_NOTIFICATIONS) ==
                PackageManager.PERMISSION_GRANTED
        } else {
            true
        }
        binding.tvNotificationStatus.text = if (notifOk) {
            "Powiadomienia: WŁĄCZONE ✓"
        } else {
            "Powiadomienia: WYŁĄCZONE ✗"
        }
        binding.tvNotificationStatus.setTextColor(
            ContextCompat.getColor(this, if (notifOk) R.color.status_ok else R.color.status_warn)
        )
    }

    private fun refreshProfileUi() {
        val p = prefs.getProfile()
        binding.tvCurrentProfile.text =
            "Profil: ${p.name} (H=${p.hue.toInt()}°, S=${(p.saturation * 100).toInt()}%, V=${(p.value * 100).toInt()}%)"

        val hueTol = p.hueTolerance.toInt()
        val satTol = (p.satTolerance * 100).toInt()
        val valTol = (p.valTolerance * 100).toInt()

        binding.seekHueTol.progress = hueTol
        binding.seekSatTol.progress = satTol
        binding.seekValTol.progress = valTol

        binding.tvHueTol.text = "Tolerancja odcienia (Hue): ${hueTol}°"
        binding.tvSatTol.text = "Tolerancja nasycenia (Sat): ${satTol}%"
        binding.tvValTol.text = "Tolerancja jasności (Val): ${valTol}%"
    }
}
EOF
