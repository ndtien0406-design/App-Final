package com.topic25.xuong_cau_flutter;

import android.app.ActivityManager;
import android.content.Context;
import android.os.Build;
import android.os.Bundle;
import android.os.PowerManager;
import android.view.Display;
import android.view.View;
import android.view.Window;
import android.view.WindowInsets;
import android.view.WindowInsetsController;
import android.view.WindowManager;
import androidx.annotation.NonNull;
import io.flutter.embedding.android.FlutterActivity;
import io.flutter.embedding.engine.FlutterEngine;
import io.flutter.plugin.common.MethodChannel;
import java.util.HashMap;
import java.util.Map;

public class MainActivity extends FlutterActivity {
    /** Device facts for the adaptive graphics quality (see device_profile.dart). */
    @Override
    public void configureFlutterEngine(@NonNull FlutterEngine flutterEngine) {
        super.configureFlutterEngine(flutterEngine);
        new MethodChannel(flutterEngine.getDartExecutor().getBinaryMessenger(), "xc/device")
                .setMethodCallHandler((call, result) -> {
                    try {
                        if ("info".equals(call.method)) {
                            result.success(deviceInfo());
                        } else if ("status".equals(call.method)) {
                            result.success(deviceStatus());
                        } else {
                            result.notImplemented();
                        }
                    } catch (Exception e) {
                        result.error("device", String.valueOf(e), null);
                    }
                });
    }

    private Map<String, Object> deviceInfo() {
        Map<String, Object> m = new HashMap<>();
        ActivityManager am = (ActivityManager) getSystemService(Context.ACTIVITY_SERVICE);
        ActivityManager.MemoryInfo mi = new ActivityManager.MemoryInfo();
        am.getMemoryInfo(mi);
        m.put("sdk", Build.VERSION.SDK_INT);
        m.put("totalMemMb", (int) (mi.totalMem / (1024 * 1024)));
        m.put("lowRam", am.isLowRamDevice());
        m.put("memClass", am.getMemoryClass());
        m.put("cores", Runtime.getRuntime().availableProcessors());
        m.put("model", Build.MODEL);
        String soc = Build.HARDWARE;
        if (Build.VERSION.SDK_INT >= 31 && Build.SOC_MODEL != null) soc = Build.SOC_MODEL;
        m.put("soc", soc);
        float hz = 60f, maxHz = 60f;
        Display d = getWindowManager().getDefaultDisplay();
        if (d != null) {
            hz = d.getRefreshRate();
            maxHz = hz;
            for (Display.Mode mode : d.getSupportedModes()) {
                if (mode.getRefreshRate() > maxHz) maxHz = mode.getRefreshRate();
            }
        }
        m.put("refreshHz", (double) hz);
        m.put("maxRefreshHz", (double) maxHz);
        return m;
    }

    private Map<String, Object> deviceStatus() {
        Map<String, Object> m = new HashMap<>();
        PowerManager pm = (PowerManager) getSystemService(Context.POWER_SERVICE);
        m.put("powerSave", pm.isPowerSaveMode());
        m.put("thermal", Build.VERSION.SDK_INT >= 29 ? pm.getCurrentThermalStatus() : 0);
        return m;
    }

    @Override
    protected void onCreate(Bundle savedInstanceState) {
        super.onCreate(savedInstanceState);
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.P) {
            Window window = getWindow();
            WindowManager.LayoutParams attributes = window.getAttributes();
            attributes.layoutInDisplayCutoutMode =
                    WindowManager.LayoutParams.LAYOUT_IN_DISPLAY_CUTOUT_MODE_SHORT_EDGES;
            window.setAttributes(attributes);
        }
        hideBars();
    }

    @Override
    public void onWindowFocusChanged(boolean hasFocus) {
        super.onWindowFocusChanged(hasFocus);
        if (hasFocus) {
            hideBars();
        }
    }

    @SuppressWarnings("deprecation")
    private void hideBars() {
        Window window = getWindow();
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.R) {
            window.setDecorFitsSystemWindows(false);
            WindowInsetsController controller = window.getInsetsController();
            if (controller != null) {
                controller.setSystemBarsBehavior(
                        WindowInsetsController.BEHAVIOR_SHOW_TRANSIENT_BARS_BY_SWIPE);
                controller.hide(WindowInsets.Type.systemBars());
            }
        } else {
            window.getDecorView().setSystemUiVisibility(
                    View.SYSTEM_UI_FLAG_IMMERSIVE_STICKY
                            | View.SYSTEM_UI_FLAG_LAYOUT_STABLE
                            | View.SYSTEM_UI_FLAG_LAYOUT_HIDE_NAVIGATION
                            | View.SYSTEM_UI_FLAG_LAYOUT_FULLSCREEN
                            | View.SYSTEM_UI_FLAG_HIDE_NAVIGATION
                            | View.SYSTEM_UI_FLAG_FULLSCREEN);
        }
    }
}
