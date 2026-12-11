package com.spaaaace.lidar_scanner_mobile

import android.content.Intent
import android.os.Handler
import android.os.Looper
import android.view.WindowManager
import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.EventChannel
import io.flutter.plugin.common.MethodChannel

class MainActivity : FlutterActivity() {
    private var renderer: CloudRenderer? = null
    private var accessory: AccessoryLink? = null
    private var created = false
    private var demo = false
    private var sink: EventChannel.EventSink? = null
    private val main = Handler(Looper.getMainLooper())
    private fun report(value: Map<String,Any?>) { main.post { sink?.success(value) } }
    override fun configureFlutterEngine(engine: FlutterEngine) {
        super.configureFlutterEngine(engine)
        window.addFlags(WindowManager.LayoutParams.FLAG_KEEP_SCREEN_ON)
        EventChannel(engine.dartExecutor.binaryMessenger,"scanner/events").setStreamHandler(object : EventChannel.StreamHandler {
            override fun onListen(arguments: Any?, events: EventChannel.EventSink?) { sink=events; accessory?.tryOpen() }
            override fun onCancel(arguments: Any?) { sink=null }
        })
        accessory=AccessoryLink(this,::report,{ renderer?.cloud(it) },{ renderer?.viewEvent(it) })
        MethodChannel(engine.dartExecutor.binaryMessenger,"scanner/native").setMethodCallHandler { call,result ->
            try {
                when(call.method) {
                    "create" -> {
                        if (renderer==null) renderer=CloudRenderer(engine.renderer,::report)
                        created = true; demo = call.argument<Boolean>("demo")==true
                        if (demo) { accessory?.pause();renderer?.demo() } else accessory?.resume()
                        result.success(renderer!!.textureId)
                    }
                    "resize" -> { renderer?.resize(call.argument<Int>("width") ?: 1280,call.argument<Int>("height") ?: 720);result.success(null) }
                    "camera" -> { renderer?.camera(call.arguments as? Map<*,*> ?: emptyMap<Any,Any>());result.success(null) }
                    "send" -> { accessory?.send(call.argument<String>("json") ?: "{}");result.success(null) }
                    "reconnect" -> { accessory?.retry();result.success(null) }
                    else -> result.notImplemented()
                }
            } catch(e: Exception) { result.error("scanner_native",e.message,null) }
        }
    }
    override fun onResume() { super.onResume();renderer?.pause(false);if (created && !demo) accessory?.resume() }
    override fun onStop() { accessory?.pause();renderer?.pause(true);super.onStop() }
    override fun onNewIntent(intent: Intent) { super.onNewIntent(intent);setIntent(intent);accessory?.tryOpen() }
    override fun onDestroy() { accessory?.close();renderer?.close();renderer=null;sink=null;super.onDestroy() }
}
