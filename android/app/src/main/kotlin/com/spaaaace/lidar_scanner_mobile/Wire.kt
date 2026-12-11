package com.spaaaace.lidar_scanner_mobile

import java.nio.ByteBuffer
import java.nio.ByteOrder
import java.util.zip.CRC32
import org.json.JSONObject

/** LSAO/1. Pure JVM codec: independent of USB read boundaries and Android APIs. */
data class Frame(val kind: Int, val session: Long, val sequence: Long, val payload: ByteArray)
object Wire {
    const val HEADER = 20
    const val MAX_POINTS = 120000
    val magic = byteArrayOf(76, 83, 65, 79)
    fun limit(kind: Int): Int = when (kind) { 1 -> 2 * 1024 * 1024; 2 -> 4096; 3 -> 32772; 4 -> 4; else -> -1 }
    fun encode(frame: Frame): ByteArray {
        require(frame.payload.size <= limit(frame.kind))
        return ByteBuffer.allocate(HEADER + frame.payload.size).order(ByteOrder.LITTLE_ENDIAN)
            .put(magic).put(1).put(frame.kind.toByte()).putShort(0).putInt(frame.session.toInt())
            .putInt(frame.sequence.toInt()).putInt(frame.payload.size).put(frame.payload).array()
    }
    fun json(value: JSONObject, session: Long): ByteArray {
        var payload = value.toString().toByteArray(Charsets.UTF_8)
        if ((HEADER + payload.size) % 512 == 0) payload += byteArrayOf(32)
        return encode(Frame(1, session, 0, payload))
    }
}
class FrameDecoder {
    private var pending = ByteArray(0)
    fun feed(bytes: ByteArray): List<Frame> {
        require(bytes.size <= 2 * 1024 * 1024 + Wire.HEADER)
        val buffer = pending + bytes
        val frames = ArrayList<Frame>()
        var offset = 0
        while (buffer.size - offset >= Wire.HEADER) {
            if (!(0..3).all { buffer[offset + it] == Wire.magic[it] }) { offset++; continue }
            val b = ByteBuffer.wrap(buffer, offset, Wire.HEADER).order(ByteOrder.LITTLE_ENDIAN)
            b.position(offset + 4)
            val version = b.get().toInt() and 255
            val kind = b.get().toInt() and 255
            val flags = b.short.toInt()
            val session = b.int.toLong() and 0xffffffffL
            val sequence = b.int.toLong() and 0xffffffffL
            val length = b.int
            if (version != 1 || flags != 0 || length < 0 || length > Wire.limit(kind)) { offset++; continue }
            if (buffer.size - offset < Wire.HEADER + length) break
            frames.add(Frame(kind, session, sequence, buffer.copyOfRange(offset + Wire.HEADER, offset + Wire.HEADER + length)))
            offset += Wire.HEADER + length
        }
        pending = buffer.copyOfRange(offset, buffer.size)
        return frames
    }
}
class CloudAssembler {
    private var session = 0L
    private var sequence = 0L
    private var bytes: ByteArray? = null
    private var offset = 0
    fun reset() { bytes = null; offset = 0 }
    fun accept(frame: Frame): ByteArray? {
        if (frame.kind == 2) {
            reset()
            val meta = JSONObject(frame.payload.toString(Charsets.UTF_8))
            val count = meta.getInt("count")
            require(count in 0..Wire.MAX_POINTS && meta.getInt("stride") == 16 && meta.getString("format") == "xyzi-f32le")
            session = frame.session; sequence = frame.sequence; bytes = ByteArray(count * 16)
            return null
        }
        val data = bytes ?: return null
        if (frame.session != session || frame.sequence != sequence) { reset(); return null }
        if (frame.kind == 3) {
            require(frame.payload.size >= 4)
            val start = ByteBuffer.wrap(frame.payload).order(ByteOrder.LITTLE_ENDIAN).int
            val length = frame.payload.size - 4
            if (start != offset || length > data.size - offset) { reset(); throw IllegalArgumentException("点云分片顺序或长度无效") }
            frame.payload.copyInto(data, offset, 4); offset += length
        }
        if (frame.kind == 4) {
            val expected = ByteBuffer.wrap(frame.payload).order(ByteOrder.LITTLE_ENDIAN).int.toLong() and 0xffffffffL
            val crc = CRC32().apply { update(data) }.value
            val complete = offset == data.size
            reset()
            require(complete && frame.payload.size == 4) { "点云快照未接收完整" }
            if (crc != expected) throw IllegalArgumentException("点云 CRC 校验失败")
            // CRC alone would not detect a truncated all-zero cloud; retain completion separately.
            return data
        }
        return null
    }
}
