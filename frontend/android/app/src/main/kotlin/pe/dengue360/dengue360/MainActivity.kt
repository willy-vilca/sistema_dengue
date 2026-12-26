package pe.dengue360.dengue360

import android.Manifest
import android.content.Context
import android.content.pm.PackageManager
import android.location.Location
import android.location.LocationListener
import android.location.LocationManager
import android.os.Build
import android.os.Bundle
import android.os.CancellationSignal
import android.os.Handler
import android.os.Looper
import android.os.SystemClock
import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel

class MainActivity : FlutterActivity() {
    private val channelName = "pe.dengue360/location"
    private val permissionRequest = 360
    private val handler = Handler(Looper.getMainLooper())
    private var pending: MethodChannel.Result? = null
    private var cancelSignal: CancellationSignal? = null
    private var listener: LocationListener? = null
    private var manager: LocationManager? = null
    private var timeout: Runnable? = null

    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, channelName).setMethodCallHandler { call, result ->
            when (call.method) {
                "tileCacheDirectory" -> result.success(cacheDir.resolve("map_tiles").absolutePath)
                "locate" -> {
                    if (pending != null) {
                        result.error("busy", "Ya se está buscando la ubicación.", null)
                    } else {
                        pending = result
                        if (!hasLocationPermission()) {
                            requestPermissions(arrayOf(Manifest.permission.ACCESS_FINE_LOCATION,
                                Manifest.permission.ACCESS_COARSE_LOCATION), permissionRequest)
                        } else locate()
                    }
                }
                else -> result.notImplemented()
            }
        }
    }

    private fun hasLocationPermission() =
        checkSelfPermission(Manifest.permission.ACCESS_FINE_LOCATION) == PackageManager.PERMISSION_GRANTED ||
        checkSelfPermission(Manifest.permission.ACCESS_COARSE_LOCATION) == PackageManager.PERMISSION_GRANTED

    override fun onRequestPermissionsResult(requestCode: Int, permissions: Array<out String>, grantResults: IntArray) {
        super.onRequestPermissionsResult(requestCode, permissions, grantResults)
        if (requestCode == permissionRequest) {
            if (hasLocationPermission()) locate() else finish(null, "Permiso de ubicación denegado.")
        }
    }

    @Suppress("MissingPermission", "DEPRECATION")
    private fun locate() {
        val service = getSystemService(Context.LOCATION_SERVICE) as LocationManager
        manager = service
        val precise = checkSelfPermission(Manifest.permission.ACCESS_FINE_LOCATION) == PackageManager.PERMISSION_GRANTED
        val providers = if (precise) listOf(LocationManager.GPS_PROVIDER, LocationManager.NETWORK_PROVIDER)
            else listOf(LocationManager.NETWORK_PROVIDER)
        try {
            val provider = providers.firstOrNull { service.isProviderEnabled(it) }
            if (provider == null) {
                finish(null, "Activa la ubicación del dispositivo o elige el punto manualmente.")
                return
            }
            val recent = service.getLastKnownLocation(provider)
            if (recent != null && SystemClock.elapsedRealtimeNanos() - recent.elapsedRealtimeNanos < 30_000_000_000L) {
                finish(recent, null)
                return
            }
            timeout = Runnable { finish(null, "No se obtuvo ubicación. Puedes registrar el punto manualmente.") }
            handler.postDelayed(timeout!!, 15000)
            if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.R) {
                val signal = CancellationSignal()
                cancelSignal = signal
                service.getCurrentLocation(provider, signal, mainExecutor) { loc ->
                    finish(loc, "No se obtuvo ubicación. Selecciona el punto manualmente.")
                }
            } else {
                val callback = object : LocationListener {
                    override fun onLocationChanged(loc: Location) { finish(loc, null) }
                    override fun onProviderDisabled(provider: String) { finish(null, "Ubicación desactivada.") }
                    override fun onProviderEnabled(provider: String) {}
                    override fun onStatusChanged(provider: String?, status: Int, extras: Bundle?) {}
                }
                listener = callback
                service.requestSingleUpdate(provider, callback, Looper.getMainLooper())
            }
        } catch (_: Exception) {
            finish(null, "No fue posible obtener la ubicación.")
        }
    }

    private fun finish(location: Location?, message: String?) {
        val result = pending ?: return
        pending = null
        timeout?.let { handler.removeCallbacks(it) }
        timeout = null
        cancelSignal?.cancel()
        cancelSignal = null
        listener?.let { manager?.removeUpdates(it) }
        listener = null
        manager = null
        if (location == null) result.error("unavailable", message ?: "Ubicación no disponible.", null)
        else result.success(mapOf("latitude" to location.latitude, "longitude" to location.longitude,
            "accuracy" to location.accuracy.toDouble()))
    }

    override fun onDestroy() {
        finish(null, "Se cerró la búsqueda de ubicación.")
        super.onDestroy()
    }
}
