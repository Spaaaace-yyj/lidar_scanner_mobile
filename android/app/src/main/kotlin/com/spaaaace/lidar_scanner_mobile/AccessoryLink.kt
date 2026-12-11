package com.spaaaace.lidar_scanner_mobile

import android.app.PendingIntent
import android.content.BroadcastReceiver
import android.content.Context
import android.content.Intent
import android.content.IntentFilter
import android.hardware.usb.UsbAccessory
import android.hardware.usb.UsbManager
import android.os.Build
import android.os.Handler
import android.os.Looper
import android.os.ParcelFileDescriptor
import android.system.ErrnoException
import android.system.Os
import android.system.OsConstants
import org.json.JSONObject
import java.io.FileDescriptor
import java.util.concurrent.ArrayBlockingQueue
import java.util.concurrent.atomic.AtomicBoolean
import java.util.concurrent.atomic.AtomicInteger

/** Foreground-only accessory endpoint. Closing a phone session NEVER shuts down Ubuntu. */
class AccessoryLink(private val context: Context, private val event: (Map<String, Any?>) -> Unit,
                    private val cloud: (ByteArray) -> Unit, private val viewEvent: (JSONObject) -> Unit) {
    companion object { private val descriptorBusy = AtomicBoolean(false) }
    private val usb = context.getSystemService(Context.USB_SERVICE) as UsbManager
    private val main = Handler(Looper.getMainLooper())
    private val action = context.packageName + ".USB_PERMISSION"
    private var active: Connection? = null
    private var foreground = false
    private var permissionPending = false
    private var closed = false
    private val receiver = object : BroadcastReceiver() {
        override fun onReceive(c: Context?, intent: Intent?) {
            if (intent?.action == UsbManager.ACTION_USB_ACCESSORY_DETACHED) disconnect("USB 已拔出，电脑继续采集")
            else {
                permissionPending = false
                val granted = usb.accessoryList?.any { matches(it) && usb.hasPermission(it) } == true
                if (intent?.action == action && !granted) state("permission", "未获得 USB 授权，请在菜单中重新连接")
                else tryOpen()
            }
        }
    }
    init {
        val filter = IntentFilter(action).apply { addAction(UsbManager.ACTION_USB_ACCESSORY_DETACHED); addAction(UsbManager.ACTION_USB_ACCESSORY_ATTACHED) }
        if (Build.VERSION.SDK_INT >= 33) context.registerReceiver(receiver, filter, Context.RECEIVER_NOT_EXPORTED)
        else @Suppress("DEPRECATION") context.registerReceiver(receiver, filter)
    }
    private fun state(value: String, message: String) = main.post { event(mapOf("type" to "link", "state" to value, "message" to message)) }
    private fun matches(a: UsbAccessory) = a.manufacturer == "Spaaaace" && a.model == "LidarScanner"
    fun resume() { foreground = true; tryOpen() }
    fun pause() { foreground = false; disconnect("手机进入后台，电脑继续采集") }
    fun retry() { permissionPending = false; disconnect("正在重新连接"); tryOpen() }
    fun tryOpen() {
        if (closed || !foreground || permissionPending) return
        active?.let { if (it.isClosing) { state("waiting", "等待旧 USB 会话释放；若持续不恢复，请拔插数据线"); return }; state(if (it.ready) "ready" else "handshaking", if (it.ready) "USB AOA · 已连接" else "正在同步电脑状态"); return }
        val accessory = usb.accessoryList?.firstOrNull { matches(it) }
        if (accessory == null) { state("waiting", "请用 USB 数据线连接已启动手机模式的电脑"); return }
        if (!usb.hasPermission(accessory)) {
            permissionPending = true
            val intent = Intent(action).setPackage(context.packageName)
            val pending = PendingIntent.getBroadcast(context, 0, intent, PendingIntent.FLAG_UPDATE_CURRENT or PendingIntent.FLAG_IMMUTABLE)
            usb.requestPermission(accessory, pending); state("permission", "请允许 Lidar Scanner 访问 USB 配件"); return
        }
        if (!descriptorBusy.compareAndSet(false, true)) {
            state("waiting", "等待旧 USB 会话释放；若持续不恢复，请拔插数据线")
            main.postDelayed({ if (!closed && foreground) tryOpen() }, 500)
            return
        }
        try {
            val pfd = usb.openAccessory(accessory) ?: throw IllegalStateException("无法打开 USB 配件")
            val connection = Connection(pfd)
            active = connection; connection.start()
            state("handshaking", "USB 已打开，正在同步电脑状态")
        } catch (e: Exception) { descriptorBusy.set(false); disconnect("USB 打开失败：${e.message}") }
    }
    fun send(json: String) {
        val c = active ?: throw IllegalStateException("USB 未连接")
        check(c.ready) { "正在同步，请稍候" }
        val message = JSONObject(json)
        require(message.getInt("id") in 1..1000000)
        check(c.queue.offer(message)) { "USB 控制队列已满，请稍候" }
    }
    fun disconnect(message: String) {
        permissionPending = false
        val old = active; old?.close(); state("waiting", message)
    }
    fun close() { closed = true; disconnect("界面已关闭"); context.unregisterReceiver(receiver) }

    private inner class Connection(private val pfd: ParcelFileDescriptor) {
        val queue = ArrayBlockingQueue<JSONObject>(32)
        private val stopped = AtomicBoolean(false)
        @Volatile var ready = false
        @Volatile var session = 0L
        @Volatile var lastReceived = System.nanoTime()
        private val fd: FileDescriptor = pfd.fileDescriptor
        private val workers = AtomicInteger(2)
        val isClosing get() = stopped.get()
        fun start() {
            // Android accessory kernels may ignore O_NONBLOCK and have no poll op.
            // Dedicated blocking I/O workers retain the descriptor until both return.
            queue.offer(JSONObject().put("id", 2147483643).put("method", "session.hello").put("params", JSONObject()))
            Thread({ try { readLoop() } finally { workerDone() } }, "aoa-read").start()
            Thread({ try { writeLoop() } finally { workerDone() } }, "aoa-write").start()
            main.postDelayed(object : Runnable {
                override fun run() {
                    if (!current()) return
                    if (System.nanoTime() - lastReceived > 8_000_000_000L) {
                        fail(IllegalStateException("电脑心跳超时；如无法重连请拔插 USB")); return
                    }
                    main.postDelayed(this, 1000)
                }
            }, 1000)
        }
        private fun current() = !stopped.get()
        private fun workerDone() {
            if (workers.decrementAndGet() == 0) {
                try { pfd.close() } catch (_: Exception) {}
                descriptorBusy.set(false)
                main.post {
                    if (active === this) {
                        active = null
                        if (foreground && !closed) main.postDelayed({ tryOpen() }, 250)
                    }
                }
            }
        }
        private fun readLoop() {
            val decoder = FrameDecoder(); val assembler = CloudAssembler(); val buffer = ByteArray(16384)
            var bytes = 0L; var stats = System.nanoTime()
            try {
                while (current()) {
                    if (current()) {
                        val count = try { Os.read(fd, buffer, 0, buffer.size) } catch (e: ErrnoException) {
                            if (e.errno == OsConstants.EAGAIN || e.errno == OsConstants.EINTR) continue else throw e
                        }
                        if (count <= 0) { Thread.sleep(5); continue }
                        bytes += count; lastReceived = System.nanoTime()
                        for (frame in decoder.feed(buffer.copyOf(count))) {
                            if (frame.kind == 1) {
                                val json = JSONObject(frame.payload.toString(Charsets.UTF_8))
                                if (json.optString("event") == "hello") {
                                    val hello = json.getJSONObject("data")
                                    require(hello.getInt("protocol") == 1) { "协议不兼容，请更新电脑和手机软件" }
                                    session = frame.session; assembler.reset(); ready = false
                                    check(queue.offer(JSONObject().put("id", 2147483645).put("method", "session.open")
                                        .put("params", JSONObject().put("protocol", 1).put("max_points", 80000))))
                                }
                                if (frame.session != session || session == 0L) continue
                                val name = json.optString("event")
                                if (name == "view.reset") assembler.reset()
                                if (name == "session.ready") { ready = true; state("ready", "USB AOA · 已连接") }
                                if (name in listOf("pose", "trajectory", "view.reset")) viewEvent(json)
                                else if (name != "heartbeat" && json.optInt("id") !in listOf(2147483643, 2147483645, 2147483646)) {
                                    main.post { if (active === this && current()) event(mapOf("type" to "message", "json" to json.toString())) }
                                }
                            } else if (frame.session == session) {
                                assembler.accept(frame)?.let { if (active === this && current()) cloud(it) }
                            }
                        }
                    }
                    val now = System.nanoTime()
                    if ((now - lastReceived) > 8_000_000_000L) throw IllegalStateException("电脑心跳超时，请检查服务")
                    if ((now - stats) > 2_000_000_000L) {
                        val speed = bytes * 1e9 / (now - stats)
                        main.post { if (active === this) event(mapOf("type" to "usb.stats", "bytes_per_second" to speed)) }
                        stats = now; bytes = 0
                    }
                }
            } catch (e: Exception) { fail(e) }
        }
        private fun writeLoop() {
            var ping = 0L
            try {
                while (current()) {
                    val now = System.nanoTime()
                    val message = queue.poll(200, java.util.concurrent.TimeUnit.MILLISECONDS) ?: if (ready && now - ping > 2_000_000_000L) {
                        ping = now; JSONObject().put("id", 2147483646).put("method", "ping").put("params", JSONObject())
                    } else continue
                    val bytes = Wire.json(message, if (message.optString("method") == "session.hello") 0 else session); var offset = 0; val deadline = now + 3_000_000_000L
                    while (offset < bytes.size && current()) {
                        if (System.nanoTime() > deadline) throw IllegalStateException("USB 写入超时，指令结果未知，请重连查看状态")
                                                try {
                            val n = Os.write(fd, bytes, offset, bytes.size - offset)
                            if (n <= 0) throw IllegalStateException("USB 写入失败")
                            offset += n
                        } catch (e: ErrnoException) {
                            if (e.errno != OsConstants.EAGAIN && e.errno != OsConstants.EINTR) throw e
                        }
                    }
                }
            } catch (e: Exception) { fail(e) }
        }
        private fun fail(error: Exception) {
            close()
            main.post {
                if (active === this) {
                    state("waiting", "${error.message}；电脑继续采集")
                }
            }
        }
        fun close() { if (stopped.compareAndSet(false, true)) { ready = false; queue.clear() } }
    }
}
