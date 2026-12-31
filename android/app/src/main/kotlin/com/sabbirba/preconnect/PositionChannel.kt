package com.sabbirba.preconnect

import android.annotation.SuppressLint
import android.app.Activity
import android.content.Context
import android.content.pm.PackageManager
import android.hardware.GeomagneticField
import android.hardware.Sensor
import android.hardware.SensorEvent
import android.hardware.SensorEventListener
import android.hardware.SensorManager
import android.location.Location
import android.location.LocationListener
import android.location.LocationManager
import android.location.LocationRequest
import android.os.Build
import android.os.Bundle
import android.view.Surface
import io.flutter.plugin.common.BinaryMessenger
import io.flutter.plugin.common.EventChannel
import kotlin.math.abs
import kotlin.math.atan2

class PositionChannel(
    private val activity: Activity,
    messenger: BinaryMessenger,
) : EventChannel.StreamHandler, SensorEventListener, LocationListener {
    private val channel = EventChannel(messenger, "preconnect/position")
    private val sensors = activity.getSystemService(Context.SENSOR_SERVICE) as SensorManager
    private val locations = activity.getSystemService(Context.LOCATION_SERVICE) as LocationManager
    private val values = mutableMapOf<String, Double>()
    private var sink: EventChannel.EventSink? = null
    private var declination = 0f

    fun configure() = channel.setStreamHandler(this)

    fun dispose() {
        stop()
        channel.setStreamHandler(null)
    }

    @SuppressLint("MissingPermission")
    override fun onListen(
        arguments: Any?,
        events: EventChannel.EventSink?,
    ) {
        sink = events
        sensors.getDefaultSensor(Sensor.TYPE_ROTATION_VECTOR)?.let {
            sensors.registerListener(this, it, SensorManager.SENSOR_DELAY_UI)
        }
        val allowed =
            activity.checkSelfPermission(android.Manifest.permission.ACCESS_FINE_LOCATION) ==
                PackageManager.PERMISSION_GRANTED
        if (!allowed) return
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.S) {
            locations.requestLocationUpdates(
                LocationManager.FUSED_PROVIDER,
                LocationRequest.Builder(1000L)
                    .setQuality(LocationRequest.QUALITY_HIGH_ACCURACY)
                    .build(),
                activity.mainExecutor,
                this,
            )
        } else if (LocationManager.GPS_PROVIDER in locations.allProviders) {
            locations.requestLocationUpdates(LocationManager.GPS_PROVIDER, 1000L, 0f, this)
        }
    }

    override fun onCancel(arguments: Any?) = stop()

    override fun onSensorChanged(event: SensorEvent) {
        val device = FloatArray(9)
        val screen = FloatArray(9)
        SensorManager.getRotationMatrixFromVector(device, event.values)
        @Suppress("DEPRECATION")
        val (right, up) =
            when (activity.windowManager.defaultDisplay.rotation) {
                Surface.ROTATION_90 -> SensorManager.AXIS_Y to SensorManager.AXIS_MINUS_X
                Surface.ROTATION_180 -> SensorManager.AXIS_MINUS_X to SensorManager.AXIS_MINUS_Y
                Surface.ROTATION_270 -> SensorManager.AXIS_MINUS_Y to SensorManager.AXIS_X
                else -> SensorManager.AXIS_X to SensorManager.AXIS_Y
            }
        SensorManager.remapCoordinateSystem(device, right, up, screen)
        val east = (screen[1] - screen[2]).toDouble()
        val north = (screen[4] - screen[5]).toDouble()
        val heading = (Math.toDegrees(atan2(east, north)) + declination + 360) % 360
        val change = abs(heading - (values["heading"] ?: 999.0))
        if (change < 1 || change > 359 && change < 361) return
        values["heading"] = heading
        sink?.success(values.toMap())
    }

    override fun onLocationChanged(location: Location) {
        declination =
            GeomagneticField(
                    location.latitude.toFloat(),
                    location.longitude.toFloat(),
                    location.altitude.toFloat(),
                    System.currentTimeMillis(),
                )
                .declination
        values["latitude"] = location.latitude
        values["longitude"] = location.longitude
        values["accuracy"] = location.accuracy.toDouble()
        sink?.success(values.toMap())
    }

    override fun onAccuracyChanged(
        sensor: Sensor?,
        accuracy: Int,
    ) = Unit

    override fun onProviderEnabled(provider: String) = Unit

    override fun onProviderDisabled(provider: String) = Unit

    @Deprecated("Deprecated in Java")
    override fun onStatusChanged(
        provider: String?,
        status: Int,
        extras: Bundle?,
    ) = Unit

    private fun stop() {
        sink = null
        values.clear()
        sensors.unregisterListener(this)
        locations.removeUpdates(this)
    }
}
