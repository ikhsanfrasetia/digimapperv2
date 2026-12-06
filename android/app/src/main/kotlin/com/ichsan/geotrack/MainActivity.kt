package com.ichsan.geotrack

import android.Manifest
import android.content.Context
import android.content.pm.PackageManager
import android.location.GnssStatus
import android.location.LocationManager
import android.os.Build
import android.os.Handler
import android.os.Looper
import android.provider.Settings
import androidx.annotation.NonNull
import androidx.annotation.RequiresApi
import androidx.core.content.ContextCompat
import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.EventChannel

class MainActivity : FlutterActivity() {
    private val GNSS_EVENT_CHANNEL = "com.ichsan.geotrack/gnss_status"
    private var gnssCallback: GnssStatus.Callback? = null

    override fun configureFlutterEngine(@NonNull flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)

        EventChannel(flutterEngine.dartExecutor.binaryMessenger, GNSS_EVENT_CHANNEL)
            .setStreamHandler(object : EventChannel.StreamHandler {
                override fun onListen(arguments: Any?, events: EventChannel.EventSink?) {
                    if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.N) {
                        registerGnssCallback(events)
                    } else {
                        events?.error("UNSUPPORTED_VERSION", "Android N (API 24+) required for GnssStatus", null)
                    }
                }

                override fun onCancel(arguments: Any?) {
                    if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.N) {
                        unregisterGnssCallback()
                    }
                }
            })

        io.flutter.plugin.common.MethodChannel(flutterEngine.dartExecutor.binaryMessenger, "com.ichsan.geotrack/pdf_renderer")
            .setMethodCallHandler { call, result ->
                when (call.method) {
                    "renderPdfPage" -> {
                        val pdfPath = call.argument<String>("pdfPath")
                        val pageIndex = call.argument<Int>("pageIndex") ?: 0
                        val outputPath = call.argument<String>("outputPath")
                        val scale = (call.argument<Double>("scale") ?: 2.0).toFloat()

                        if (pdfPath == null || outputPath == null) {
                            result.error("INVALID_ARGS", "pdfPath and outputPath are required", null)
                            return@setMethodCallHandler
                        }

                        Thread {
                            var pfd: android.os.ParcelFileDescriptor? = null
                            var renderer: android.graphics.pdf.PdfRenderer? = null
                            var page: android.graphics.pdf.PdfRenderer.Page? = null
                            try {
                                val file = java.io.File(pdfPath)
                                if (!file.exists()) {
                                    Handler(Looper.getMainLooper()).post {
                                        result.error("FILE_NOT_FOUND", "PDF file not found", null)
                                    }
                                    return@Thread
                                }
                                pfd = android.os.ParcelFileDescriptor.open(file, android.os.ParcelFileDescriptor.MODE_READ_ONLY)
                                renderer = android.graphics.pdf.PdfRenderer(pfd)
                                if (pageIndex < 0 || pageIndex >= renderer.pageCount) {
                                    Handler(Looper.getMainLooper()).post {
                                        result.error("PAGE_OUT_OF_BOUNDS", "Invalid pageIndex", null)
                                    }
                                    return@Thread
                                }
                                page = renderer.openPage(pageIndex)
                                val w = (page.width * scale).toInt().coerceAtLeast(1)
                                val h = (page.height * scale).toInt().coerceAtLeast(1)
                                val bitmap = android.graphics.Bitmap.createBitmap(w, h, android.graphics.Bitmap.Config.ARGB_8888)
                                bitmap.eraseColor(android.graphics.Color.WHITE)
                                page.render(bitmap, null, null, android.graphics.pdf.PdfRenderer.Page.RENDER_MODE_FOR_DISPLAY)

                                val outFile = java.io.File(outputPath)
                                outFile.parentFile?.mkdirs()
                                java.io.FileOutputStream(outFile).use { out ->
                                    bitmap.compress(android.graphics.Bitmap.CompressFormat.PNG, 95, out)
                                }
                                bitmap.recycle()

                                Handler(Looper.getMainLooper()).post {
                                    result.success(true)
                                }
                            } catch (e: Exception) {
                                Handler(Looper.getMainLooper()).post {
                                    result.error("RENDER_ERROR", e.message, null)
                                }
                            } finally {
                                page?.close()
                                renderer?.close()
                                pfd?.close()
                            }
                        }.start()
                    }
                    "getPdfPageCount" -> {
                        val pdfPath = call.argument<String>("pdfPath")
                        if (pdfPath == null) {
                            result.error("INVALID_ARGS", "pdfPath required", null)
                            return@setMethodCallHandler
                        }
                        var pfd: android.os.ParcelFileDescriptor? = null
                        var renderer: android.graphics.pdf.PdfRenderer? = null
                        try {
                            val file = java.io.File(pdfPath)
                            pfd = android.os.ParcelFileDescriptor.open(file, android.os.ParcelFileDescriptor.MODE_READ_ONLY)
                            renderer = android.graphics.pdf.PdfRenderer(pfd)
                            result.success(renderer.pageCount)
                        } catch (e: Exception) {
                            result.error("PAGE_COUNT_ERROR", e.message, null)
                        } finally {
                            renderer?.close()
                            pfd?.close()
                        }
                    }
                    else -> result.notImplemented()
                }
            }

        io.flutter.plugin.common.MethodChannel(flutterEngine.dartExecutor.binaryMessenger, "com.ichsan.geotrack/device_info")
            .setMethodCallHandler { call, result ->
                when (call.method) {
                    "getAndroidId" -> {
                        try {
                            val androidId = Settings.Secure.getString(
                                applicationContext.contentResolver,
                                Settings.Secure.ANDROID_ID
                            )
                            result.success(androidId)
                        } catch (e: Exception) {
                            result.success(null)
                        }
                    }
                    else -> result.notImplemented()
                }
            }
    }

    @RequiresApi(Build.VERSION_CODES.N)
    private fun registerGnssCallback(events: EventChannel.EventSink?) {
        val locationManager = getSystemService(Context.LOCATION_SERVICE) as? LocationManager ?: return

        if (ContextCompat.checkSelfPermission(this, Manifest.permission.ACCESS_FINE_LOCATION)
            != PackageManager.PERMISSION_GRANTED) {
            events?.error("PERMISSION_DENIED", "ACCESS_FINE_LOCATION permission not granted", null)
            return
        }

        gnssCallback = object : GnssStatus.Callback() {
            override fun onSatelliteStatusChanged(status: GnssStatus) {
                val satCount = status.satelliteCount
                val satellites = ArrayList<Map<String, Any?>>()
                var usedInFixCount = 0
                var totalCn0 = 0.0

                for (i in 0 until satCount) {
                    val used = status.usedInFix(i)
                    if (used) {
                        usedInFixCount++
                    }
                    val cn0 = status.getCn0DbHz(i)
                    totalCn0 += cn0

                    val satMap = HashMap<String, Any?>()
                    satMap["svid"] = status.getSvid(i)
                    satMap["constellationType"] = status.getConstellationType(i)
                    satMap["elevation"] = status.getElevationDegrees(i)
                    satMap["azimuth"] = status.getAzimuthDegrees(i)
                    satMap["cn0DbHz"] = cn0
                    satMap["usedInFix"] = used
                    satMap["hasEphemeris"] = status.hasEphemerisData(i)
                    satMap["hasAlmanac"] = status.hasAlmanacData(i)

                    if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) {
                        if (status.hasCarrierFrequencyHz(i)) {
                            satMap["carrierFrequencyHz"] = status.getCarrierFrequencyHz(i).toDouble()
                        } else {
                            satMap["carrierFrequencyHz"] = null
                        }
                    } else {
                        satMap["carrierFrequencyHz"] = null
                    }

                    satellites.add(satMap)
                }

                val avgCn0 = if (satCount > 0) totalCn0 / satCount else 0.0

                val resultMap = HashMap<String, Any?>()
                resultMap["timestamp"] = System.currentTimeMillis()
                resultMap["satellitesVisible"] = satCount
                resultMap["satellitesUsedInFix"] = usedInFixCount
                resultMap["averageCn0"] = avgCn0
                resultMap["satellites"] = satellites

                Handler(Looper.getMainLooper()).post {
                    events?.success(resultMap)
                }
            }
        }

        try {
            locationManager.registerGnssStatusCallback(gnssCallback!!, Handler(Looper.getMainLooper()))
        } catch (e: SecurityException) {
            events?.error("SECURITY_EXCEPTION", e.message, null)
        }
    }

    @RequiresApi(Build.VERSION_CODES.N)
    private fun unregisterGnssCallback() {
        if (gnssCallback != null) {
            val locationManager = getSystemService(Context.LOCATION_SERVICE) as? LocationManager
            locationManager?.unregisterGnssStatusCallback(gnssCallback!!)
            gnssCallback = null
        }
    }
}
