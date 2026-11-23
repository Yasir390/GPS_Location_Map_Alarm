package com.pouchai.pouchai

import kotlin.math.asin
import kotlin.math.cos
import kotlin.math.hypot
import kotlin.math.max
import kotlin.math.min
import kotlin.math.sin
import kotlin.math.sqrt

/**
 * A wake-up target: a single point, a circle, or a polygon (3–6 corners; rectangles are
 * 4-corner polygons). [points] is a flat list: lat0, lng0, lat1, lng1, …
 */
data class Zone(val type: String, val points: DoubleArray, val circleRadius: Double) {

    companion object {
        const val POINT = "point"
        const val CIRCLE = "circle"
        const val POLYGON = "polygon"
        private const val EARTH_R = 6_371_000.0

        fun point(lat: Double, lng: Double) = Zone(POINT, doubleArrayOf(lat, lng), 0.0)

        /** Builds a zone from raw values, falling back to a point if they don't make sense. */
        fun of(type: String?, pts: DoubleArray?, circleRadius: Double, lat: Double, lng: Double): Zone {
            if (pts == null || pts.size < 2 || pts.size % 2 != 0) return point(lat, lng)
            return when (type) {
                POLYGON -> if (pts.size >= 6) Zone(POLYGON, pts, 0.0) else point(lat, lng)
                CIRCLE -> Zone(CIRCLE, pts.copyOf(2), max(circleRadius, 1.0))
                else -> Zone(POINT, pts.copyOf(2), 0.0)
            }
        }

        fun haversine(lat1: Double, lng1: Double, lat2: Double, lng2: Double): Double {
            val dLat = Math.toRadians(lat2 - lat1)
            val dLng = Math.toRadians(lng2 - lng1)
            val a = sin(dLat / 2) * sin(dLat / 2) +
                cos(Math.toRadians(lat1)) * cos(Math.toRadians(lat2)) * sin(dLng / 2) * sin(dLng / 2)
            return 2 * EARTH_R * asin(min(1.0, sqrt(a)))
        }
    }

    /** Metres from (lat, lng) to the zone. 0 when inside a circle or polygon. */
    fun distanceFrom(lat: Double, lng: Double): Double = when (type) {
        CIRCLE -> max(0.0, haversine(lat, lng, points[0], points[1]) - circleRadius)
        POLYGON -> polygonDistance(lat, lng)
        else -> haversine(lat, lng, points[0], points[1])
    }

    /**
     * Projects the corners onto a flat plane centred on the phone (accurate to well under
     * 1% at city scale), then: inside → 0, else the shortest distance to any edge.
     */
    private fun polygonDistance(lat: Double, lng: Double): Double {
        val n = points.size / 2
        val k = cos(Math.toRadians(lat))
        val xs = DoubleArray(n) { Math.toRadians(points[it * 2 + 1] - lng) * EARTH_R * k }
        val ys = DoubleArray(n) { Math.toRadians(points[it * 2] - lat) * EARTH_R }

        // Even-odd ray cast from the origin (the phone).
        var inside = false
        var j = n - 1
        for (i in 0 until n) {
            if ((ys[i] > 0) != (ys[j] > 0)) {
                val xCross = xs[i] + (0 - ys[i]) * (xs[j] - xs[i]) / (ys[j] - ys[i])
                if (xCross > 0) inside = !inside
            }
            j = i
        }
        if (inside) return 0.0

        var best = Double.MAX_VALUE
        j = n - 1
        for (i in 0 until n) {
            best = min(best, segmentDistance(xs[j], ys[j], xs[i], ys[i]))
            j = i
        }
        return best
    }

    /** Distance from the origin to segment (ax,ay)-(bx,by). */
    private fun segmentDistance(ax: Double, ay: Double, bx: Double, by: Double): Double {
        val dx = bx - ax
        val dy = by - ay
        val len2 = dx * dx + dy * dy
        val t = if (len2 == 0.0) 0.0 else ((-ax * dx - ay * dy) / len2).coerceIn(0.0, 1.0)
        return hypot(ax + t * dx, ay + t * dy)
    }

    fun pointsAsList(): List<Double> = points.toList()

    fun serialize(): String = points.joinToString(",")

    override fun equals(other: Any?) =
        other is Zone && type == other.type && points.contentEquals(other.points) && circleRadius == other.circleRadius

    override fun hashCode() = 31 * (31 * type.hashCode() + points.contentHashCode()) + circleRadius.hashCode()
}
