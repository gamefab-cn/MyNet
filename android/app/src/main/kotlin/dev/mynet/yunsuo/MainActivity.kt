package dev.mynet.yunsuo

import android.app.Activity
import android.content.Intent
import android.content.pm.PackageManager
import android.net.Uri
import android.net.VpnService
import android.provider.Settings
import androidx.core.content.ContextCompat
import androidx.core.content.FileProvider
import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.EventChannel
import io.flutter.plugin.common.MethodCall
import io.flutter.plugin.common.MethodChannel
import io.nekohasekai.libbox.Libbox
import java.io.File

class MainActivity : FlutterActivity() {
    companion object {
        private const val METHOD_CHANNEL = "yunsuo/android_vpn"
        private const val EVENT_CHANNEL = "yunsuo/android_vpn_events"
        private const val REQ_VPN_PREPARE = 1001
    }

    private var pendingPrepareResult: MethodChannel.Result? = null

    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)

        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, METHOD_CHANNEL)
            .setMethodCallHandler { call, result ->
                handleMethodCall(call, result)
            }

        EventChannel(flutterEngine.dartExecutor.binaryMessenger, EVENT_CHANNEL)
            .setStreamHandler(object : EventChannel.StreamHandler {
                override fun onListen(arguments: Any?, events: EventChannel.EventSink?) {
                    VpnStateBus.attachSink(events)
                }

                override fun onCancel(arguments: Any?) {
                    VpnStateBus.attachSink(null)
                }
            })
    }

    private fun handleMethodCall(call: MethodCall, result: MethodChannel.Result) {
        when (call.method) {
            "prepareVpn" -> {
                val intent = VpnService.prepare(this)
                if (intent == null) {
                    result.success(true)
                } else {
                    if (pendingPrepareResult != null) {
                        result.error("BUSY", "正在等待 VPN 授权确认", null)
                        return
                    }
                    pendingPrepareResult = result
                    @Suppress("DEPRECATION")
                    startActivityForResult(intent, REQ_VPN_PREPARE)
                }
            }
            "startVpn" -> {
                val configJson = call.argument<String>("configJson") ?: ""
                val profileName = call.argument<String>("profileName") ?: "云梭"
                val intent = Intent(this, YunSuoVpnService::class.java).apply {
                    action = YunSuoVpnService.ACTION_START
                    putExtra(YunSuoVpnService.EXTRA_CONFIG_JSON, configJson)
                    putExtra(YunSuoVpnService.EXTRA_PROFILE_NAME, profileName)
                }
                ContextCompat.startForegroundService(this, intent)
                result.success(null)
            }
            "stopVpn" -> {
                val intent = Intent(this, YunSuoVpnService::class.java).apply {
                    action = YunSuoVpnService.ACTION_STOP
                }
                startService(intent)
                result.success(null)
            }
            "getStatus" -> {
                val version = runCatching {
                    YunSuoVpnService.ensureLibboxSetup(applicationContext)
                    Libbox.version()
                }.getOrDefault("")
                val map = hashMapOf<String, Any?>(
                    "running" to VpnStateBus.isRunning,
                    "profileName" to VpnStateBus.activeProfileName,
                    "libboxVersion" to version,
                )
                VpnStateBus.lastError?.let { map["error"] = it }
                result.success(map)
            }
            "checkConfig" -> {
                val configJson = call.argument<String>("configJson") ?: ""
                val error = try {
                    YunSuoVpnService.ensureLibboxSetup(applicationContext)
                    Libbox.checkConfig(configJson)
                    null
                } catch (e: Exception) {
                    e.message ?: e.toString()
                }
                result.success(error)
            }
            "listInstalledApps" -> {
                val apps = queryLauncherApps()
                result.success(apps)
            }
            "installApk" -> {
                val apkPath = call.argument<String>("apkPath") ?: ""
                if (apkPath.isBlank()) {
                    result.error("INVALID_ARG", "缺少 APK 路径", null)
                    return
                }
                try {
                    val file = File(apkPath)
                    val uri: Uri = FileProvider.getUriForFile(
                        this,
                        "$packageName.fileprovider",
                        file,
                    )
                    val installIntent = Intent(Intent.ACTION_VIEW).apply {
                        setDataAndType(uri, "application/vnd.android.package-archive")
                        addFlags(Intent.FLAG_GRANT_READ_URI_PERMISSION)
                        addFlags(Intent.FLAG_ACTIVITY_NEW_TASK)
                    }
                    startActivity(installIntent)
                    result.success(null)
                } catch (e: Exception) {
                    result.error("INSTALL_FAILED", e.message ?: e.toString(), null)
                }
            }
            "openVpnSettings" -> {
                val intent = Intent(Settings.ACTION_VPN_SETTINGS).apply {
                    addFlags(Intent.FLAG_ACTIVITY_NEW_TASK)
                }
                startActivity(intent)
                result.success(null)
            }
            else -> result.notImplemented()
        }
    }

    private fun queryLauncherApps(): List<Map<String, String>> {
        val pm = packageManager
        val intent = Intent(Intent.ACTION_MAIN).apply {
            addCategory(Intent.CATEGORY_LAUNCHER)
        }
        val resolveInfos = pm.queryIntentActivities(intent, PackageManager.MATCH_ALL)
        val seen = HashSet<String>()
        val list = ArrayList<Map<String, String>>()
        for (info in resolveInfos) {
            val pkg = info.activityInfo?.packageName ?: continue
            if (pkg == packageName || !seen.add(pkg)) continue
            val label = info.loadLabel(pm)?.toString()?.trim().orEmpty()
            list.add(
                mapOf(
                    "packageName" to pkg,
                    "label" to if (label.isEmpty()) pkg else label,
                ),
            )
        }
        list.sortBy { it["label"]?.lowercase() ?: "" }
        return list
    }

    @Suppress("DEPRECATION")
    override fun onActivityResult(requestCode: Int, resultCode: Int, data: Intent?) {
        if (requestCode == REQ_VPN_PREPARE) {
            val pending = pendingPrepareResult
            pendingPrepareResult = null
            pending?.success(resultCode == Activity.RESULT_OK)
            return
        }
        super.onActivityResult(requestCode, resultCode, data)
    }
}
