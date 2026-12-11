package com.spaaaace.lidar_scanner_mobile

import org.json.JSONObject
import org.junit.Assert.*
import org.junit.Test

class LatestViewEventsTest {
    private fun pose(index: Int) = JSONObject("""{"event":"pose","data":{"pose":[$index,0,0,0,0,0,1]}}""")
    @Test fun slowRendererReceivesLatestPoseWithoutReplayingBacklog() {
        val events = LatestViewEvents()
        repeat(10000) { events.offer(pose(it)) }
        val batch = events.take()
        assertEquals(9999, batch.pose!!.getJSONObject("data").getJSONArray("pose").getInt(0))
        assertEquals(9999L, events.replacedPoses)
        assertNull(events.take().pose)
    }
    @Test fun resetDiscardsOldPoseAndTrajectoryButRetainsNewProjectState() {
        val events = LatestViewEvents()
        events.offer(pose(1)); events.offer(JSONObject("""{"event":"trajectory","data":{"points":[[1,0,0]]}}"""))
        val old = events.generation
        events.offer(JSONObject("""{"event":"view.reset"}""")); events.offer(pose(2))
        val batch = events.take()
        assertTrue(batch.reset); assertTrue(batch.generation > old); assertNull(batch.trajectory)
        assertEquals(2, batch.pose!!.getJSONObject("data").getJSONArray("pose").getInt(0))
        assertFalse(events.take().reset)
    }
}
