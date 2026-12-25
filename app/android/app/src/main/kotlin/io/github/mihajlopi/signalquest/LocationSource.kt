// Copyright (C) 2026 MihajloPi and SignalQuest contributors
// SPDX-License-Identifier: GPL-3.0-or-later

package io.github.mihajlopi.signalquest

import android.annotation.SuppressLint
import android.app.Activity
import android.hardware.GeomagneticField
import android.hardware.Sensor
import android.hardware.SensorEvent
import android.hardware.SensorEventListener
import android.hardware.SensorManager
import android.location.GnssStatus
import android.location.Location
import android.location.LocationListener
import android.location.LocationManager
import android.os.Build
import android.os.Bundle
import android.os.Handler
import android.os.Looper
import android.view.Surface
import io.flutter.plugin.common.EventChannel

/**
 * Sends the network position, the satellite position, the satellites in view and the heading of
 * the phone to Dart, as long as somebody listens. The location permission must have been granted.
 */
class LocationSource(private val activity: Activity) : EventChannel.StreamHandler {
    private val locationManager = activity.getSystemService(LocationManager::class.java)
    private val sensorManager = activity.getSystemService(SensorManager::class.java)
    private var sink: EventChannel.EventSink? = null

    /** Degrees to add to a magnetic heading to get a true one. */
    private var declination = 0f
    private var lastHeadingNanos = 0L

    private val locationListener =
        object : LocationListener {
            override fun onLocationChanged(location: Location) = sendFix(location)

            override fun onProviderEnabled(provider: String) = sendProviders()

            override fun onProviderDisabled(provider: String) = sendProviders()

            // Without this, Android 9 and older crash when the state changes.
            @Deprecated("Deprecated in Java")
            override fun onStatusChanged(provider: String?, status: Int, extras: Bundle?) = Unit
        }

    private val gnssCallback =
        object : GnssStatus.Callback() {
            override fun onSatelliteStatusChanged(status: GnssStatus) = sendSatellites(status)
        }

    private val sensorListener =
        object : SensorEventListener {
            override fun onSensorChanged(event: SensorEvent) = sendHeading(event)

            override fun onAccuracyChanged(sensor: Sensor?, accuracy: Int) = Unit
        }

    @SuppressLint("MissingPermission")
    override fun onListen(arguments: Any?, events: EventChannel.EventSink) {
        sink = events
        sendProviders()
        for (provider in listOf(LocationManager.NETWORK_PROVIDER, LocationManager.GPS_PROVIDER)) {
            if (provider !in locationManager.allProviders) continue
            try {
                locationManager.requestLocationUpdates(
                    provider,
                    UPDATE_INTERVAL_MS,
                    0f,
                    locationListener,
                    Looper.getMainLooper(),
                )
            } catch (e: SecurityException) {
                // Only the approximate position is allowed; satellites need the exact one.
                continue
            }
        }
        try {
            locationManager.registerGnssStatusCallback(
                gnssCallback,
                Handler(Looper.getMainLooper()),
            )
        } catch (e: SecurityException) {
            // As above.
        }
        sensorManager.getDefaultSensor(Sensor.TYPE_ROTATION_VECTOR)?.let {
            sensorManager.registerListener(sensorListener, it, SensorManager.SENSOR_DELAY_UI)
        }
    }

    override fun onCancel(arguments: Any?) {
        sink = null
        locationManager.removeUpdates(locationListener)
        locationManager.unregisterGnssStatusCallback(gnssCallback)
        sensorManager.unregisterListener(sensorListener)
    }

    private fun isEnabled(provider: String) =
        provider in locationManager.allProviders && locationManager.isProviderEnabled(provider)

    private fun sendProviders() {
        sink?.success(
            mapOf(
                "type" to "providers",
                "network" to isEnabled(LocationManager.NETWORK_PROVIDER),
                "satellite" to isEnabled(LocationManager.GPS_PROVIDER),
            )
        )
    }

    private fun sendFix(location: Location) {
        declination =
            GeomagneticField(
                    location.latitude.toFloat(),
                    location.longitude.toFloat(),
                    location.altitude.toFloat(),
                    System.currentTimeMillis(),
                )
                .declination
        val fromNetwork = location.provider == LocationManager.NETWORK_PROVIDER
        sink?.success(
            mapOf(
                "type" to "fix",
                "source" to if (fromNetwork) "network" else "satellite",
                "latitude" to location.latitude,
                "longitude" to location.longitude,
                "accuracy" to location.accuracy.toDouble(),
                "altitude" to if (location.hasAltitude()) location.altitude else null,
                "time" to location.time,
                "declination" to declination.toDouble(),
            )
        )
    }

    private fun sendSatellites(status: GnssStatus) {
        // A satellite that is received on two frequencies is listed twice: keep the stronger one.
        val strongest =
            (0 until status.satelliteCount)
                .groupBy { status.getConstellationType(it) to status.getSvid(it) }
                .values
                .map { signals ->
                    val best = signals.maxBy { status.getCn0DbHz(it) }
                    mapOf(
                        "system" to systemName(status.getConstellationType(best)),
                        "id" to status.getSvid(best),
                        "signal" to status.getCn0DbHz(best).toDouble(),
                        "elevation" to status.getElevationDegrees(best).toDouble(),
                        "azimuth" to status.getAzimuthDegrees(best).toDouble(),
                        "used" to signals.any { status.usedInFix(it) },
                    )
                }
        sink?.success(mapOf("type" to "satellites", "list" to strongest))
    }

    private fun systemName(constellation: Int) =
        when (constellation) {
            GnssStatus.CONSTELLATION_GPS -> "GPS"
            GnssStatus.CONSTELLATION_GLONASS -> "GLONASS"
            GnssStatus.CONSTELLATION_GALILEO -> "Galileo"
            GnssStatus.CONSTELLATION_BEIDOU -> "BeiDou"
            GnssStatus.CONSTELLATION_QZSS -> "QZSS"
            GnssStatus.CONSTELLATION_IRNSS -> "NavIC"
            GnssStatus.CONSTELLATION_SBAS -> "SBAS"
            else -> "Other"
        }

    private fun sendHeading(event: SensorEvent) {
        if (event.timestamp - lastHeadingNanos < HEADING_INTERVAL_NANOS) return
        lastHeadingNanos = event.timestamp
        val device = FloatArray(9)
        SensorManager.getRotationMatrixFromVector(device, event.values)
        val (x, y) =
            when (displayRotation()) {
                Surface.ROTATION_90 -> SensorManager.AXIS_Y to SensorManager.AXIS_MINUS_X
                Surface.ROTATION_180 -> SensorManager.AXIS_MINUS_X to SensorManager.AXIS_MINUS_Y
                Surface.ROTATION_270 -> SensorManager.AXIS_MINUS_Y to SensorManager.AXIS_X
                else -> SensorManager.AXIS_X to SensorManager.AXIS_Y
            }
        val screen = FloatArray(9)
        SensorManager.remapCoordinateSystem(device, x, y, screen)
        val orientation = SensorManager.getOrientation(screen, FloatArray(3))
        val magnetic = Math.toDegrees(orientation[0].toDouble())
        sink?.success(
            mapOf("type" to "heading", "degrees" to (magnetic + declination + 360) % 360)
        )
    }

    private fun displayRotation() =
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.R) {
            activity.display?.rotation
        } else {
            @Suppress("DEPRECATION") activity.windowManager.defaultDisplay.rotation
        }

    private companion object {
        const val UPDATE_INTERVAL_MS = 1000L
        const val HEADING_INTERVAL_NANOS = 60_000_000L
    }
}
