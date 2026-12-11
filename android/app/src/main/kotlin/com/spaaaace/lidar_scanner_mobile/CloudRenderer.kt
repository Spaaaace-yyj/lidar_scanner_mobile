package com.spaaaace.lidar_scanner_mobile

import android.opengl.EGL14
import android.opengl.EGLConfig
import android.opengl.EGLContext
import android.opengl.EGLDisplay
import android.opengl.EGLSurface
import android.opengl.GLES30 as GL
import android.opengl.Matrix
import android.os.Handler
import android.os.HandlerThread
import android.view.Surface
import io.flutter.view.TextureRegistry
import org.json.JSONObject
import java.nio.ByteBuffer
import java.nio.ByteOrder
import java.util.concurrent.CountDownLatch
import java.util.concurrent.TimeUnit
import java.util.concurrent.atomic.AtomicReference
import kotlin.math.*

/** XYZI buffers go directly from USB into a GLES VBO. Dart only sees texture ID and metrics. */
class CloudRenderer(registry: TextureRegistry, private val report: (Map<String, Any?>) -> Unit) {
    private val producer = registry.createSurfaceProducer()
    val textureId: Long get() = producer.id()
    private val thread = HandlerThread("scanner-gles").apply { start() }
    private val handler = Handler(thread.looper)
    private data class Cloud(val generation: Long, val bytes: ByteArray, val receivedNs: Long)
    private val pending = AtomicReference<Cloud?>(null)
    private val viewEvents = LatestViewEvents()
    private var display: EGLDisplay = EGL14.EGL_NO_DISPLAY
    private var context: EGLContext = EGL14.EGL_NO_CONTEXT
    private var surface: EGLSurface = EGL14.EGL_NO_SURFACE
    private var config: EGLConfig? = null
    private var nativeSurface: Surface? = null
    @Volatile private var available = true
    @Volatile private var closed = false
    @Volatile private var paused = false
    private var width = 1280; private var height = 720
    private var program = 0
    private val buffers = IntArray(4)
    private var pointCount = 0
    private var vertexBuffer: ByteBuffer = ByteBuffer.allocateDirect(16).order(ByteOrder.LITTLE_ENDIAN)
    private var yaw = .8f; private var pitch = .7f; private var distance = 16f
    private var center = floatArrayOf(0f, 0f, 1f)
    private var bounds = floatArrayOf(-6f,-5f,0f,6f,5f,3f)
    private var follow = false; private var colorMode = 0; private var pointSize = 2.5f
    private val path = ArrayList<FloatArray>()
    private var pose: FloatArray? = null
    private var pathDirty = true
    private val projection = FloatArray(16); private val view = FloatArray(16); private val mvp = FloatArray(16)
    private var frames = 0; private var statsAt = System.nanoTime()
    private var clouds = 0
    private var lastCloudNs = 0L; private var cloudWaitMs = 0.0
    private var lastPoseNs = 0L
    fun resize(w: Int, h: Int) {
        val ratio = min(1.0, 1600.0 / max(1, w)); val rw = max(16, (w * ratio).toInt()); val rh = max(16, (h * ratio).toInt())
        producer.setSize(rw, rh)
        handler.post { width = rw; height = rh; dropSurface() }
    }
    fun cloud(bytes: ByteArray) { if (!closed) pending.set(Cloud(viewEvents.generation, bytes, System.nanoTime())) }
    fun pause(value: Boolean) { paused = value }
    fun viewEvent(json: JSONObject) {
        viewEvents.offer(json)
        if (json.optString("event") == "view.reset") pending.set(null)
    }
    fun camera(args: Map<*, *>) {
        handler.post {
            fun number(name: String, fallback: Float = 0f) = (args[name] as? Number)?.toFloat() ?: fallback
            when (args["action"]) {
                "orbit" -> { follow = false; yaw -= number("dx") * .006f; pitch = (pitch + number("dy") * .006f).coerceIn(.05f,1.56f) }
                "pan" -> {
                    follow = false; val x = number("dx") * distance * .002f; val y = number("dy") * distance * .002f
                    center[0] += -sin(yaw) * x - cos(yaw) * y; center[1] += cos(yaw) * x - sin(yaw) * y
                }
                "zoom" -> distance = (distance / number("scale", 1f).coerceIn(.5f,2f)).coerceIn(.3f,2000f)
                "follow" -> follow = args["enabled"] == true
                "fit" -> {
                    follow = false; center = FloatArray(3) { (bounds[it] + bounds[it+3]) / 2 }
                    val dx = bounds[3]-bounds[0]; val dy = bounds[4]-bounds[1]; val dz = bounds[5]-bounds[2]
                    distance = max(2f,sqrt(dx*dx+dy*dy+dz*dz)*1.3f)
                }
                "top" -> { follow = false; pitch = 1.56f; yaw = 0f }
                "style" -> { colorMode = number("color").toInt().coerceIn(0,2); pointSize = number("size",2.5f).coerceIn(1f,8f) }
            }
        }
    }
    private fun shader(kind: Int, text: String): Int {
        val value = GL.glCreateShader(kind); GL.glShaderSource(value,text); GL.glCompileShader(value)
        val ok = IntArray(1); GL.glGetShaderiv(value,GL.GL_COMPILE_STATUS,ok,0)
        check(ok[0] != 0) { GL.glGetShaderInfoLog(value) }; return value
    }
    private fun initialize() {
        display = EGL14.eglGetDisplay(EGL14.EGL_DEFAULT_DISPLAY)
        check(EGL14.eglInitialize(display, IntArray(2),0,IntArray(2),0)) { "EGL 初始化失败" }
        val values = intArrayOf(EGL14.EGL_RENDERABLE_TYPE,0x40,EGL14.EGL_SURFACE_TYPE,EGL14.EGL_WINDOW_BIT,
            EGL14.EGL_RED_SIZE,8,EGL14.EGL_GREEN_SIZE,8,EGL14.EGL_BLUE_SIZE,8,EGL14.EGL_ALPHA_SIZE,8,EGL14.EGL_DEPTH_SIZE,24,EGL14.EGL_NONE)
        val configs = arrayOfNulls<EGLConfig>(1); val count = IntArray(1)
        EGL14.eglChooseConfig(display,values,0,configs,0,1,count,0); check(count[0] > 0) { "需要 OpenGL ES 3.0" }; config = configs[0]
        context = EGL14.eglCreateContext(display,config,EGL14.EGL_NO_CONTEXT,intArrayOf(EGL14.EGL_CONTEXT_CLIENT_VERSION,3,EGL14.EGL_NONE),0)
        check(context != EGL14.EGL_NO_CONTEXT)
    }
    private fun ensureSurface(): Boolean {
        if (!available) return false
        if (display == EGL14.EGL_NO_DISPLAY) initialize()
        val current = producer.surface
        if (nativeSurface !== current || surface == EGL14.EGL_NO_SURFACE) {
            dropSurface(); nativeSurface = current
            surface = EGL14.eglCreateWindowSurface(display,config,current,intArrayOf(EGL14.EGL_NONE),0)
            check(surface != EGL14.EGL_NO_SURFACE) { "无法创建渲染窗口" }
        }
        check(EGL14.eglMakeCurrent(display,surface,surface,context)) { "无法绑定渲染窗口" }
        if (program == 0) {
            val vs = shader(GL.GL_VERTEX_SHADER,"""#version 300 es
                precision highp float;
                layout(location=0) in vec4 xyzi;
                uniform mat4 mvp; uniform float size; uniform int mode; uniform vec3 solid;
                out vec3 color;
                void main() {
                    bool invalid = any(isnan(xyzi.xyz)) || any(isinf(xyzi.xyz));
                    gl_Position = invalid ? vec4(2.,2.,2.,1.) : mvp * vec4(xyzi.xyz,1.);
                    gl_PointSize = size;
                    float t = mode == 1 ? clamp(xyzi.w/255.,0.,1.) : clamp((xyzi.z+1.)/6.,0.,1.);
                    color = mode == 2 ? solid : mix(vec3(.12,.70,.92),vec3(.98,.76,.30),t);
                }
            """)
            val fs = shader(GL.GL_FRAGMENT_SHADER,"""#version 300 es
                precision mediump float; in vec3 color; out vec4 outputColor;
                void main() { outputColor = vec4(color,1.); }
            """)
            program = GL.glCreateProgram(); GL.glAttachShader(program,vs); GL.glAttachShader(program,fs); GL.glLinkProgram(program)
            val ok = IntArray(1); GL.glGetProgramiv(program,GL.GL_LINK_STATUS,ok,0); check(ok[0] != 0) { GL.glGetProgramInfoLog(program) }
            GL.glDeleteShader(vs); GL.glDeleteShader(fs); GL.glGenBuffers(4,buffers,0)
            val grid = ArrayList<Float>()
            for (i in -30..30) { grid.addAll(listOf(i.toFloat(),-30f,0f,0f,i.toFloat(),30f,0f,0f,-30f,i.toFloat(),0f,0f,30f,i.toFloat(),0f,0f)) }
            upload(buffers[1], grid.toFloatArray())
        }
        return true
    }
    private fun upload(id: Int, floats: FloatArray) {
        val bytes = ByteBuffer.allocateDirect(floats.size*4).order(ByteOrder.LITTLE_ENDIAN).asFloatBuffer(); bytes.put(floats).position(0)
        GL.glBindBuffer(GL.GL_ARRAY_BUFFER,id); GL.glBufferData(GL.GL_ARRAY_BUFFER,floats.size*4,bytes,GL.GL_DYNAMIC_DRAW)
    }
    private fun draw(id: Int, count: Int, type: Int, mode: Int, r: Float, g: Float, b: Float) {
        if (count == 0) return
        GL.glUniform1i(GL.glGetUniformLocation(program,"mode"),mode); GL.glUniform3f(GL.glGetUniformLocation(program,"solid"),r,g,b)
        GL.glBindBuffer(GL.GL_ARRAY_BUFFER,id); GL.glEnableVertexAttribArray(0); GL.glVertexAttribPointer(0,4,GL.GL_FLOAT,false,16,0)
        GL.glDrawArrays(type,0,count)
    }
    private fun render() {
        if (!ensureSurface()) return
        val events = viewEvents.take()
        if (events.reset) { pointCount = 0; path.clear(); pose = null; pathDirty = true; lastCloudNs = 0; lastPoseNs = 0 }
        events.trajectory?.let { json ->
            path.clear(); val a = json.getJSONObject("data").getJSONArray("points")
            for (i in 0 until min(12000, a.length())) { val v = a.getJSONArray(i); path.add(FloatArray(3) { v.getDouble(it).toFloat() }) }
            pathDirty = true
        }
        events.pose?.let { json ->
            val a = json.getJSONObject("data").getJSONArray("pose")
            val latest = FloatArray(7) { a.getDouble(it).toFloat() }
            if (latest.all { it.isFinite() }) {
                pose = latest; lastPoseNs = events.poseReceivedNs
                path.add(latest.copyOf(3))
                if (path.size > 12000) { val thinned = path.filterIndexed { index, _ -> index % 2 == 0 }; path.clear(); path.addAll(thinned) }
                pathDirty = true
            }
        }
        val next = pending.get()
        // A reset/new static PCD can arrive after take(). Retain its newer
        // generation for the next frame instead of consuming and losing it.
        next?.takeIf { it.generation <= events.generation && pending.compareAndSet(it, null) }?.let { snapshot ->
            if (snapshot.generation != events.generation) return@let
            val data = snapshot.bytes
            lastCloudNs = snapshot.receivedNs; cloudWaitMs = (System.nanoTime() - lastCloudNs) / 1e6; clouds++
            pointCount = data.size/16
            if (vertexBuffer.capacity() < data.size) vertexBuffer = ByteBuffer.allocateDirect(data.size).order(ByteOrder.LITTLE_ENDIAN)
            vertexBuffer.clear(); vertexBuffer.put(data); vertexBuffer.flip()
            GL.glBindBuffer(GL.GL_ARRAY_BUFFER,buffers[0]); GL.glBufferData(GL.GL_ARRAY_BUFFER,data.size,vertexBuffer,GL.GL_DYNAMIC_DRAW)
            if (pointCount > 0) {
                val v = vertexBuffer.asFloatBuffer(); val low = FloatArray(3) { Float.POSITIVE_INFINITY }; val high = FloatArray(3) { Float.NEGATIVE_INFINITY }
                for (i in 0 until pointCount) for (j in 0..2) { val n = v.get(i*4+j); if (n.isFinite()) { low[j]=min(low[j],n); high[j]=max(high[j],n) } }
                if (low.all { it.isFinite() } && high.all { it.isFinite() }) bounds = low+high
            }
        }
        if (follow) pose?.let { center = it.copyOf(3) }
        if (pathDirty) {
            val points = FloatArray(path.size*4)
            path.forEachIndexed { index,p -> for (i in 0..2) points[index*4+i]=p[i] }
            upload(buffers[2],points); pathDirty=false
        }
        GL.glViewport(0,0,width,height); GL.glEnable(GL.GL_DEPTH_TEST); GL.glClearColor(.035f,.052f,.078f,1f)
        GL.glClear(GL.GL_COLOR_BUFFER_BIT or GL.GL_DEPTH_BUFFER_BIT); GL.glUseProgram(program)
        Matrix.perspectiveM(projection,0,50f,width.toFloat()/max(1,height),.03f,max(200f,distance*4))
        val horizontal=distance*cos(pitch)
        Matrix.setLookAtM(view,0,center[0]+horizontal*cos(yaw),center[1]+horizontal*sin(yaw),center[2]+distance*sin(pitch),center[0],center[1],center[2],0f,0f,1f)
        Matrix.multiplyMM(mvp,0,projection,0,view,0); GL.glUniformMatrix4fv(GL.glGetUniformLocation(program,"mvp"),1,false,mvp,0)
        GL.glUniform1f(GL.glGetUniformLocation(program,"size"),pointSize)
        draw(buffers[1],61*4,GL.GL_LINES,2,.10f,.16f,.21f)
        draw(buffers[0],pointCount,GL.GL_POINTS,colorMode,.25f,.85f,.75f)
        draw(buffers[2],path.size,GL.GL_LINE_STRIP,2,1f,.72f,.24f)
        pose?.let { p ->
            val qx=p[3];val qy=p[4];val qz=p[5];val qw=p[6]
            val axis=FloatArray(24)
            val ends=arrayOf(floatArrayOf(1-2*(qy*qy+qz*qz),2*(qx*qy+qw*qz),2*(qx*qz-qw*qy)),
                floatArrayOf(2*(qx*qy-qw*qz),1-2*(qx*qx+qz*qz),2*(qy*qz+qw*qx)),floatArrayOf(2*(qx*qz+qw*qy),2*(qy*qz-qw*qx),1-2*(qx*qx+qy*qy)))
            for (a in 0..2) for (j in 0..2) { axis[a*8+j]=p[j];axis[a*8+4+j]=p[j]+ends[a][j]*.6f }
            upload(buffers[3],axis)
            draw(buffers[3],6,GL.GL_LINES,2,1f,.45f,.3f)
        }
        if (!EGL14.eglSwapBuffers(display,surface)) { dropSurface(); return }
        frames++; val now=System.nanoTime()
        if (now-statsAt>2_000_000_000L) {
            report(mapOf("type" to "render.stats","fps" to frames*1e9/(now-statsAt),"points" to pointCount,"width" to width,"height" to height,
                "cloud_hz" to clouds*1e9/(now-statsAt), "cloud_wait_ms" to cloudWaitMs,
                "cloud_age_ms" to if (lastCloudNs == 0L) null else (now-lastCloudNs)/1e6,
                "pose_age_ms" to if (lastPoseNs == 0L) null else (now-lastPoseNs)/1e6,
                "replaced_poses" to viewEvents.replacedPoses))
            frames=0;clouds=0;statsAt=now
        }
    }
    private val frame = object : Runnable {
        override fun run() {
            if (closed) return
            try { if (!paused) render() } catch (e: Exception) { report(mapOf("type" to "render.error","message" to (e.message ?: "渲染失败"))); paused=true }
            handler.postDelayed(this,if (paused) 100 else 16)
        }
    }
    init {
        producer.setSize(width, height)
        producer.setCallback(object : TextureRegistry.SurfaceProducer.Callback {
            override fun onSurfaceAvailable() { available = true; handler.post { dropSurface() } }
            override fun onSurfaceCleanup() {
                available = false
                val done = CountDownLatch(1)
                handler.post { dropSurface(); done.countDown() }
                done.await(500, TimeUnit.MILLISECONDS)
            }
        })
        handler.post(frame)
    }
    private fun dropSurface() {
        if (display != EGL14.EGL_NO_DISPLAY && surface != EGL14.EGL_NO_SURFACE) {
            EGL14.eglMakeCurrent(display,EGL14.EGL_NO_SURFACE,EGL14.EGL_NO_SURFACE,EGL14.EGL_NO_CONTEXT)
            EGL14.eglDestroySurface(display,surface)
        }
        surface=EGL14.EGL_NO_SURFACE;nativeSurface=null
    }
    fun demo() {
        val random = java.util.Random(17); val data=ByteBuffer.allocate(60000*16).order(ByteOrder.LITTLE_ENDIAN)
        repeat(60000) { i ->
            val x=random.nextFloat()*12-6;val y=random.nextFloat()*10-5;val z=random.nextFloat()*3.2f
            val point=when(i%5) {0->floatArrayOf(-6f,y,z);1->floatArrayOf(6f,y,z);2->floatArrayOf(x,-5f,z);3->floatArrayOf(x,5f,z);else->floatArrayOf(x,y,0f)}
            point.forEach { data.putFloat(it) };data.putFloat(random.nextFloat()*255)
        }; cloud(data.array()); camera(mapOf("action" to "fit"))
    }
    fun close() {
        if (closed) return
        closed=true;handler.removeCallbacksAndMessages(null);pending.set(null)
        val done = CountDownLatch(1)
        handler.post {
            dropSurface()
            if (display != EGL14.EGL_NO_DISPLAY) { EGL14.eglDestroyContext(display,context);EGL14.eglTerminate(display) }
            done.countDown();thread.quitSafely()
        }
        done.await(1000, TimeUnit.MILLISECONDS)
        producer.release()
    }
}
