#!/usr/bin/env bash
set -euo pipefail

mkdir -p app/src/main/java/com/psxautofarm/app/{capture,engine,model,overlay,prefs,service,ui,vision}
mkdir -p app/src/main/res/{drawable,layout,values,xml}

cat <<'EOF' > settings.gradle.kts
pluginManagement {
    repositories {
        google()
        mavenCentral()
        gradlePluginPortal()
    }
}
dependencyResolutionManagement {
    repositoriesMode.set(RepositoriesMode.FAIL_ON_PROJECT_REPOS)
    repositories {
        google()
        mavenCentral()
    }
}
rootProject.name = "PSXAutoFarm"
include(":app")
EOF

cat <<'EOF' > build.gradle.kts
plugins {
    id("com.android.application") version "8.5.2" apply false
    id("org.jetbrains.kotlin.android") version "1.9.24" apply false
}
EOF

cat <<'EOF' > gradle.properties
org.gradle.jvmargs=-Xmx2048m -Dfile.encoding=UTF-8
android.useAndroidX=true
kotlin.code.style=official
android.nonTransitiveRClass=true
EOF

cat <<'EOF' > app/build.gradle.kts
plugins {
    id("com.android.application")
    id("org.jetbrains.kotlin.android")
}

android {
    namespace = "com.psxautofarm.app"
    compileSdk = 34

    defaultConfig {
        applicationId = "com.psxautofarm.app"
        minSdk = 26
        targetSdk = 33
        versionCode = 1
        versionName = "1.0.0"
    }

    buildTypes {
        release {
            isMinifyEnabled = false
            proguardFiles(
                getDefaultProguardFile("proguard-android-optimize.txt"),
                "proguard-rules.pro"
            )
        }
    }

    compileOptions {
        sourceCompatibility = JavaVersion.VERSION_17
        targetCompatibility = JavaVersion.VERSION_17
    }

    kotlinOptions {
        jvmTarget = "17"
    }

    buildFeatures {
        viewBinding = true
    }
}

dependencies {
    implementation("androidx.core:core-ktx:1.13.1")
    implementation("androidx.appcompat:appcompat:1.7.0")
    implementation("com.google.android.material:material:1.12.0")
    implementation("org.jetbrains.kotlinx:kotlinx-coroutines-android:1.8.1")
}
EOF

cat <<'EOF' > app/src/main/AndroidManifest.xml
<?xml version="1.0" encoding="utf-8"?>
<manifest xmlns:android="http://schemas.android.com/apk/res/android">

    <uses-permission android:name="android.permission.SYSTEM_ALERT_WINDOW" />
    <uses-permission android:name="android.permission.FOREGROUND_SERVICE" />
    <uses-permission android:name="android.permission.FOREGROUND_SERVICE_MEDIA_PROJECTION" />
    <uses-permission android:name="android.permission.POST_NOTIFICATIONS" />

    <application
        android:allowBackup="true"
        android:icon="@drawable/ic_app_logo"
        android:label="@string/app_name"
        android:roundIcon="@drawable/ic_app_logo"
        android:supportsRtl="true"
        android:theme="@style/Theme.PSXAutoFarm">

        <activity
            android:name=".ui.MainActivity"
            android:exported="true">
            <intent-filter>
                <action android:name="android.intent.action.MAIN" />
                <category android:name="android.intent.category.LAUNCHER" />
            </intent-filter>
        </activity>

        <service
            android:name=".service.FloatingControlService"
            android:enabled="true"
            android:exported="false"
            android:foregroundServiceType="mediaProjection" />

        <service
            android:name=".service.AutoTapAccessibilityService"
            android:exported="true"
            android:label="@string/accessibility_service_label"
            android:permission="android.permission.BIND_ACCESSIBILITY_SERVICE">
            <intent-filter>
                <action android:name="android.accessibilityservice.AccessibilityService" />
            </intent-filter>
            <meta-data
                android:name="android.accessibilityservice"
                android:resource="@xml/accessibility_service_config" />
        </service>

    </application>
</manifest>
EOF

cat <<'EOF' > app/src/main/res/xml/accessibility_service_config.xml
<?xml version="1.0" encoding="utf-8"?>
<accessibility-service xmlns:android="http://schemas.android.com/apk/res/android"
    android:accessibilityFeedbackType="feedbackGeneric"
    android:accessibilityFlags="flagDefault"
    android:canPerformGestures="true"
    android:description="@string/accessibility_service_description"
    android:notificationTimeout="100" />
EOF

cat <<'EOF' > app/src/main/res/values/strings.xml
<resources>
    <string name="app_name">PSX Auto Farm</string>
    <string name="accessibility_service_label">PSX Auto Farm – Wykonywanie kliknięć</string>
    <string name="accessibility_service_description">Umożliwia automatyczne klikanie wykrytych skrzynek oraz opcjonalne obracanie kamery w grze Roblox Pet Simulator X.</string>
</resources>
EOF

cat <<'EOF' > app/src/main/res/values/colors.xml
<resources>
    <color name="primary">#00BCD4</color>
    <color name="primary_dark">#008BA3</color>
    <color name="accent">#FF4081</color>
    <color name="bg_dark">#12161F</color>
    <color name="card_dark">#1C2331</color>
    <color name="text_light">#F5F7FA</color>
    <color name="text_muted">#9AA5B1</color>
    <color name="status_ok">#22C55E</color>
    <color name="status_warn">#EF4444</color>
</resources>
EOF

cat <<'EOF' > app/src/main/res/values/themes.xml
<resources>
    <style name="Theme.PSXAutoFarm" parent="Theme.MaterialComponents.DayNight.NoActionBar">
        <item name="colorPrimary">@color/primary</item>
        <item name="colorPrimaryVariant">@color/primary_dark</item>
        <item name="colorOnPrimary">@color/text_light</item>
        <item name="android:statusBarColor">@color/bg_dark</item>
        <item name="android:windowBackground">@color/bg_dark</item>
    </style>
</resources>
EOF

cat <<'EOF' > app/src/main/res/drawable/ic_app_logo.xml
<vector xmlns:android="http://schemas.android.com/apk/res/android"
    android:width="108dp"
    android:height="108dp"
    android:viewportWidth="24"
    android:viewportHeight="24">
    <path
        android:fillColor="#00BCD4"
        android:pathData="M12,2A10,10 0 1,0 22,12A10,10 0 0,0 12,2Z" />
    <path
        android:fillColor="#FFFFFF"
        android:pathData="M6,9h12v2H6zM7,12h10v6H7zM11,13v2h2v-2z" />
</vector>
EOF

cat <<'EOF' > app/src/main/res/drawable/bg_floating_panel.xml
<?xml version="1.0" encoding="utf-8"?>
<shape xmlns:android="http://schemas.android.com/apk/res/android"
    android:shape="rectangle">
    <solid android:color="#E6151B26" />
    <corners android:radius="14dp" />
    <stroke
        android:width="1.5dp"
        android:color="#00BCD4" />
</shape>
EOF

cat <<'EOF' > app/src/main/res/layout/layout_floating_panel.xml
<?xml version="1.0" encoding="utf-8"?>
<LinearLayout xmlns:android="http://schemas.android.com/apk/res/android"
    android:layout_width="210dp"
    android:layout_height="wrap_content"
    android:background="@drawable/bg_floating_panel"
    android:orientation="vertical"
    android:padding="10dp">

    <LinearLayout
        android:id="@+id/dragHandle"
        android:layout_width="match_parent"
        android:layout_height="wrap_content"
        android:gravity="center_vertical"
        android:orientation="horizontal"
        android:paddingBottom="6dp">

        <TextView
            android:layout_width="0dp"
            android:layout_height="wrap_content"
            android:layout_weight="1"
            android:text="☰ PSX Auto Farm"
            android:textColor="#00E5FF"
            android:textSize="13sp"
            android:textStyle="bold" />

        <Button
            android:id="@+id/btnClose"
            android:layout_width="28dp"
            android:layout_height="28dp"
            android:backgroundTint="#334155"
            android:insetTop="0dp"
            android:insetBottom="0dp"
            android:padding="0dp"
            android:text="✕"
            android:textColor="#FFFFFF"
            android:textSize="12sp" />
    </LinearLayout>

    <TextView
        android:id="@+id/tvStatus"
        android:layout_width="match_parent"
        android:layout_height="wrap_content"
        android:layout_marginBottom="8dp"
        android:text="Gotowy (Zatrzymano)"
        android:textColor="#E2E8F0"
        android:textSize="11sp" />

    <LinearLayout
        android:layout_width="match_parent"
        android:layout_height="wrap_content"
        android:orientation="horizontal">

        <Button
            android:id="@+id/btnStart"
            android:layout_width="0dp"
            android:layout_height="36dp"
            android:layout_marginEnd="4dp"
            android:layout_weight="1"
            android:backgroundTint="#16A34A"
            android:insetTop="0dp"
            android:insetBottom="0dp"
            android:text="START"
            android:textColor="#FFFFFF"
            android:textSize="11sp"
            android:textStyle="bold" />

        <Button
            android:id="@+id/btnStop"
            android:layout_width="0dp"
            android:layout_height="36dp"
            android:layout_marginStart="4dp"
            android:layout_weight="1"
            android:backgroundTint="#DC2626"
            android:insetTop="0dp"
            android:insetBottom="0dp"
            android:text="STOP"
            android:textColor="#FFFFFF"
            android:textSize="11sp"
            android:textStyle="bold" />
    </LinearLayout>

    <Button
        android:id="@+id/btnCalibrate"
        android:layout_width="match_parent"
        android:layout_height="34dp"
        android:layout_marginTop="6dp"
        android:backgroundTint="#0284C7"
        android:insetTop="0dp"
        android:insetBottom="0dp"
        android:text="Pipeta (Kalibruj skrzynkę)"
        android:textAllCaps="false"
        android:textColor="#FFFFFF"
        android:textSize="11sp" />

    <CheckBox
        android:id="@+id/cbAutoRotate"
        android:layout_width="match_parent"
        android:layout_height="wrap_content"
        android:layout_marginTop="4dp"
        android:buttonTint="#00E5FF"
        android:minHeight="0dp"
        android:paddingVertical="2dp"
        android:text="Auto-obrót gdy brak celu"
        android:textColor="#CBD5E1"
        android:textSize="11sp" />

</LinearLayout>
EOF

cat <<'EOF' > app/src/main/res/layout/activity_main.xml
<?xml version="1.0" encoding="utf-8"?>
<ScrollView xmlns:android="http://schemas.android.com/apk/res/android"
    android:layout_width="match_parent"
    android:layout_height="match_parent"
    android:background="@color/bg_dark"
    android:padding="16dp">

    <LinearLayout
        android:layout_width="match_parent"
        android:layout_height="wrap_content"
        android:orientation="vertical">

        <TextView
            android:layout_width="match_parent"
            android:layout_height="wrap_content"
            android:text="PSX Auto Farm"
            android:textColor="@color/primary"
            android:textSize="24sp"
            android:textStyle="bold" />

        <TextView
            android:layout_width="match_parent"
            android:layout_height="wrap_content"
            android:layout_marginBottom="16dp"
            android:text="Pet Simulator X Classic Event • Xiaomi 11 Lite 5G (Android 13)"
            android:textColor="@color/text_muted"
            android:textSize="13sp" />

        <LinearLayout
            android:layout_width="match_parent"
            android:layout_height="wrap_content"
            android:layout_marginBottom="14dp"
            android:background="@color/card_dark"
            android:orientation="vertical"
            android:padding="14dp">

            <TextView
                android:layout_width="match_parent"
                android:layout_height="wrap_content"
                android:layout_marginBottom="10dp"
                android:text="1. Wymagane uprawnienia Android 13 / MIUI"
                android:textColor="@color/text_light"
                android:textSize="15sp"
                android:textStyle="bold" />

            <TextView
                android:id="@+id/tvOverlayStatus"
                android:layout_width="match_parent"
                android:layout_height="wrap_content"
                android:text="Nakładka ekranowa: ..."
                android:textColor="@color/text_light" />

            <Button
                android:id="@+id/btnGrantOverlay"
                android:layout_width="match_parent"
                android:layout_height="wrap_content"
                android:layout_marginBottom="8dp"
                android:text="Włącz wyświetlanie nad innymi aplikacjami" />

            <TextView
                android:id="@+id/tvAccessibilityStatus"
                android:layout_width="match_parent"
                android:layout_height="wrap_content"
                android:text="Usługa ułatwień dostępu (kliknięcia): ..."
                android:textColor="@color/text_light" />

            <Button
                android:id="@+id/btnOpenAccessibility"
                android:layout_width="match_parent"
                android:layout_height="wrap_content"
                android:layout_marginBottom="8dp"
                android:text="Otwórz Ułatwienia dostępu" />

            <TextView
                android:id="@+id/tvNotificationStatus"
                android:layout_width="match_parent"
                android:layout_height="wrap_content"
                android:text="Powiadomienia (Foreground Service): ..."
                android:textColor="@color/text_light" />

            <Button
                android:id="@+id/btnGrantNotification"
                android:layout_width="match_parent"
                android:layout_height="wrap_content"
                android:text="Zezwól na powiadomienia" />
        </LinearLayout>

        <LinearLayout
            android:layout_width="match_parent"
            android:layout_height="wrap_content"
            android:layout_marginBottom="16dp"
            android:background="@color/card_dark"
            android:orientation="vertical"
            android:padding="14dp">

            <TextView
                android:layout_width="match_parent"
                android:layout_height="wrap_content"
                android:layout_marginBottom="6dp"
                android:text="2. Profil detekcji skrzynek (HSV)"
                android:textColor="@color/text_light"
                android:textSize="15sp"
                android:textStyle="bold" />

            <TextView
                android:id="@+id/tvCurrentProfile"
                android:layout_width="match_parent"
                android:layout_height="wrap_content"
                android:layout_marginBottom="10dp"
                android:text="Profil: Klasyczna skrzynka"
                android:textColor="@color/primary"
                android:textSize="13sp" />

            <LinearLayout
                android:layout_width="match_parent"
                android:layout_height="wrap_content"
                android:layout_marginBottom="10dp"
                android:orientation="horizontal">

                <Button
                    android:id="@+id/btnPresetClassic"
                    android:layout_width="0dp"
                    android:layout_height="wrap_content"
                    android:layout_marginEnd="4dp"
                    android:layout_weight="1"
                    android:text="Brąz/Złoto"
                    android:textSize="11sp" />

                <Button
                    android:id="@+id/btnPresetGold"
                    android:layout_width="0dp"
                    android:layout_height="wrap_content"
                    android:layout_marginHorizontal="4dp"
                    android:layout_weight="1"
                    android:text="Złota"
                    android:textSize="11sp" />

                <Button
                    android:id="@+id/btnPresetBlue"
                    android:layout_width="0dp"
                    android:layout_height="wrap_content"
                    android:layout_marginStart="4dp"
                    android:layout_weight="1"
                    android:text="Niebieska"
                    android:textSize="11sp" />
            </LinearLayout>

            <TextView
                android:id="@+id/tvHueTol"
                android:layout_width="match_parent"
                android:layout_height="wrap_content"
                android:text="Tolerancja odcienia (Hue): 18°"
                android:textColor="@color/text_light"
                android:textSize="12sp" />

            <SeekBar
                android:id="@+id/seekHueTol"
                android:layout_width="match_parent"
                android:layout_height="wrap_content"
                android:max="45"
                android:progress="18" />

            <TextView
                android:id="@+id/tvSatTol"
                android:layout_width="match_parent"
                android:layout_height="wrap_content"
                android:text="Tolerancja nasycenia (Sat): 28%"
                android:textColor="@color/text_light"
                android:textSize="12sp" />

            <SeekBar
                android:id="@+id/seekSatTol"
                android:layout_width="match_parent"
                android:layout_height="wrap_content"
                android:max="60"
                android:progress="28" />

            <TextView
                android:id="@+id/tvValTol"
                android:layout_width="match_parent"
                android:layout_height="wrap_content"
                android:text="Tolerancja jasności (Val): 32%"
                android:textColor="@color/text_light"
                android:textSize="12sp" />

            <SeekBar
                android:id="@+id/seekValTol"
                android:layout_width="match_parent"
                android:layout_height="wrap_content"
                android:max="65"
                android:progress="32" />

            <androidx.appcompat.widget.SwitchCompat
                android:id="@+id/switchExcludeHud"
                android:layout_width="match_parent"
                android:layout_height="wrap_content"
                android:layout_marginTop="6dp"
                android:checked="true"
                android:text="Ignoruj strefy HUD Robloxa (joystick, skok, czat)"
                android:textColor="@color/text_light"
                android:textSize="12sp" />

            <androidx.appcompat.widget.SwitchCompat
                android:id="@+id/switchAutoRotate"
                android:layout_width="match_parent"
                android:layout_height="wrap_content"
                android:checked="false"
                android:text="Auto-obrót kamery gdy brak skrzynek na ekranie"
                android:textColor="@color/text_light"
                android:textSize="12sp" />
        </LinearLayout>

        <Button
            android:id="@+id/btnLaunchOverlay"
            android:layout_width="match_parent"
            android:layout_height="54dp"
            android:backgroundTint="@color/status_ok"
            android:text="URUCHOM PŁYWAJĄCE OKNO"
            android:textColor="#FFFFFF"
            android:textStyle="bold" />

        <TextView
            android:layout_width="match_parent"
            android:layout_height="wrap_content"
            android:layout_marginTop="10dp"
            android:text="Wskazówka: Po uruchomieniu okna przejdź do Robloxa, użyj przycisku 'Pipeta' na pływającym oknie i dotknij skrzynki na arenie, a następnie kliknij START."
            android:textColor="@color/text_muted"
            android:textSize="12sp" />

    </LinearLayout>
</ScrollView>
EOF

cat <<'EOF' > app/src/main/java/com/psxautofarm/app/model/DetectionModels.kt
package com.psxautofarm.app.model

import android.graphics.RectF

data class HsvProfile(
    val name: String,
    val hue: Float,
    val saturation: Float,
    val value: Float,
    val hueTolerance: Float = 18f,
