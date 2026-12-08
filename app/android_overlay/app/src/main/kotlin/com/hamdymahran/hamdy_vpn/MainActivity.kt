package com.hamdymahran.hamdy_vpn

import android.app.UiModeManager
import android.content.Context
import android.content.res.Configuration
import android.content.pm.PackageManager
import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel

class MainActivity : FlutterActivity() {
    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, "hm/device")
            .setMethodCallHandler { call, result ->
                if (call.method == "isTv") {
                    val ui = getSystemService(Context.UI_MODE_SERVICE) as UiModeManager
                    val tv = ui.currentModeType == Configuration.UI_MODE_TYPE_TELEVISION ||
                        packageManager.hasSystemFeature(PackageManager.FEATURE_LEANBACK)
                    result.success(tv)
                } else {
                    result.notImplemented()
                }
            }
    }
}
