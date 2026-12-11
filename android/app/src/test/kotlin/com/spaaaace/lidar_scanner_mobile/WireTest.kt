package com.spaaaace.lidar_scanner_mobile
import java.io.File
import java.nio.ByteBuffer
import java.nio.ByteOrder
import org.json.JSONObject
import org.junit.Assert.*
import org.junit.Test
class WireTest {
    private fun hex(s: String) = s.chunked(2).map { it.toInt(16).toByte() }.toByteArray()
    private fun fixture(): JSONObject {
        val file = listOf(File("../../protocol/usb_golden.json"),File("protocol/usb_golden.json")).first { it.isFile }
        return JSONObject(file.readText())
    }
    @Test fun fragmentedGoldenAndCloudCrc() {
        val f=fixture();val decoder=FrameDecoder();val records=ArrayList<Frame>()
        for(b in hex(f.getString("request_hex")))records.addAll(decoder.feed(byteArrayOf(b)))
        assertEquals(1,records.size);assertEquals(f.getLong("session"),records[0].session)
        assertEquals("status",JSONObject(records[0].payload.toString(Charsets.UTF_8)).getString("method"))
        assertArrayEquals(hex(f.getString("request_hex")),Wire.encode(records[0]))
        val frames=f.getJSONArray("cloud_frames_hex");val assembler=CloudAssembler();var result:ByteArray?=null
        for(i in 0 until frames.length()) for(frame in decoder.feed(hex(frames.getString(i)))) result=assembler.accept(frame)?:result
        assertArrayEquals(hex(f.getString("xyzi_hex")),result)
    }
    @Test fun malformedHeaderResyncAndLengthBounds() {
        val good=Wire.encode(Frame(1,3,0,"{}".toByteArray()))
        val bad=ByteBuffer.allocate(20).order(ByteOrder.LITTLE_ENDIAN).put(Wire.magic).put(1).put(3).putShort(0).putInt(1).putInt(1).putInt(Int.MAX_VALUE).array()
        assertEquals(1,FrameDecoder().feed("stale".toByteArray()+bad+good).size)
    }
    @Test fun rejectsTruncatedAllZeroCloud() {
        val a=CloudAssembler()
        a.accept(Frame(2,1,1,"""{"count":1,"stride":16,"format":"xyzi-f32le"}""".toByteArray()))
        val crc=java.util.zip.CRC32().apply{update(ByteArray(16))}.value
        try { a.accept(Frame(4,1,1,ByteBuffer.allocate(4).order(ByteOrder.LITTLE_ENDIAN).putInt(crc.toInt()).array()));fail("partial cloud accepted") }
        catch(_:IllegalArgumentException){}
    }
    @Test fun rejectsWrongOffsetAndStaleGeneration() {
        val a=CloudAssembler();a.accept(Frame(2,1,1,"""{"count":1,"stride":16,"format":"xyzi-f32le"}""".toByteArray()))
        assertNull(a.accept(Frame(3,2,1,ByteArray(20))))
        assertNull(a.accept(Frame(4,1,1,ByteArray(4))))
    }
    @Test fun jsonPacketBoundaryIsTerminated() {
        val data=Wire.json(JSONObject().put("v","x".repeat(484)),1)
        assertEquals(513,data.size)
        assertEquals(32,data.last().toInt())
        val decoded=FrameDecoder().feed(data).single()
        assertEquals(484,JSONObject(decoded.payload.toString(Charsets.UTF_8)).getString("v").length)
    }

}
