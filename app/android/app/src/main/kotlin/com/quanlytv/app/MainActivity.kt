package com.quanlytv.app

import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel

class MainActivity : FlutterActivity() {
    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, "quanlytv/update").setMethodCallHandler { call, result ->
            val path = call.argument<String>("path")
            if (call.method == "install" && path != null) Updates.install(applicationContext, path, result)
            else result.notImplemented()
        }
    }
}
