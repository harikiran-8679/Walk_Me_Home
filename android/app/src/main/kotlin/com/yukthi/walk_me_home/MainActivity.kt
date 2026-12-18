package com.yukthi.walk_me_home

import android.os.BatteryManager
import android.content.Intent
import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel

class MainActivity : FlutterActivity() {
    override fun configureFlutterEngine(engine: FlutterEngine) {
        super.configureFlutterEngine(engine)
        MethodChannel(engine.dartExecutor.binaryMessenger, "walk_me_home/share")
            .setMethodCallHandler { call, result ->
                if (call.method == "send") {
                    val share = Intent(Intent.ACTION_SEND).apply {
                        type = "text/plain"
                        putExtra(Intent.EXTRA_TEXT, call.arguments as String)
                    }
                    startActivity(Intent.createChooser(share, "Share private guardian invite"))
                    result.success(null)
                } else result.notImplemented()
            }
        MethodChannel(engine.dartExecutor.binaryMessenger, "walk_me_home/battery")
            .setMethodCallHandler { call, result ->
                if (call.method == "percent") {
                    val battery = getSystemService(BATTERY_SERVICE) as BatteryManager
                    result.success(battery.getIntProperty(BatteryManager.BATTERY_PROPERTY_CAPACITY))
                } else {
                    result.notImplemented()
                }
            }
    }
}
