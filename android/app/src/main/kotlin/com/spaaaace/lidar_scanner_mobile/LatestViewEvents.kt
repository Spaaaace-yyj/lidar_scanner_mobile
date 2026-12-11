package com.spaaaace.lidar_scanner_mobile

import org.json.JSONObject

/** One slot per view event, rather than a growing GLES Handler pose backlog. */
class LatestViewEvents {
    data class Batch(val generation: Long, val reset: Boolean, val trajectory: JSONObject?,
                     val pose: JSONObject?, val poseReceivedNs: Long)
    @Volatile var generation = 0L
        private set
    private var reset = false
    private var trajectory: JSONObject? = null
    private var pose: JSONObject? = null
    private var poseReceivedNs = 0L
    @Volatile var replacedPoses = 0L
        private set

    @Synchronized fun offer(json: JSONObject) {
        when (json.optString("event")) {
            "view.reset" -> { generation++; reset = true; trajectory = null; pose = null; poseReceivedNs = 0 }
            "trajectory" -> trajectory = json
            "pose" -> {
                if (pose != null) replacedPoses++
                pose = json; poseReceivedNs = System.nanoTime()
            }
        }
    }

    @Synchronized fun take(): Batch {
        val batch = Batch(generation, reset, trajectory, pose, poseReceivedNs)
        reset = false; trajectory = null; pose = null
        return batch
    }
}
