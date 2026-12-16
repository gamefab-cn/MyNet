package dev.mynet.yunsuo

import android.app.NotificationChannel
import android.app.NotificationManager
import android.app.PendingIntent
import android.content.Context
import android.content.Intent
import android.content.pm.PackageManager
import android.content.pm.ServiceInfo
import android.net.ConnectivityManager
import android.net.IpPrefix
import android.net.LinkAddress
import android.net.Network
import android.net.NetworkCapabilities
import android.net.NetworkRequest
import android.net.VpnService
import android.os.Build
import android.os.Handler
import android.os.HandlerThread
import android.os.ParcelFileDescriptor
import android.os.Process
import android.system.Os
import android.system.OsConstants
import android.util.Log
import androidx.core.app.NotificationCompat
import androidx.core.app.ServiceCompat
import io.nekohasekai.libbox.BridgeOptions
import io.nekohasekai.libbox.BridgeSession
import io.nekohasekai.libbox.CommandServer
import io.nekohasekai.libbox.CommandServerHandler
import io.nekohasekai.libbox.ConnectionOwner
import io.nekohasekai.libbox.InterfaceUpdateListener
import io.nekohasekai.libbox.Libbox
import io.nekohasekai.libbox.LocalDNSTransport
import io.nekohasekai.libbox.NeighborUpdateListener
import io.nekohasekai.libbox.NetworkInterfaceIterator
import io.nekohasekai.libbox.Notification as LibboxNotification
import io.nekohasekai.libbox.OverrideOptions
import io.nekohasekai.libbox.PlatformInterface
import io.nekohasekai.libbox.PlatformUser
import io.nekohasekai.libbox.RoutePrefix
import io.nekohasekai.libbox.SetupOptions
import io.nekohasekai.libbox.ShellSession
import io.nekohasekai.libbox.StringIterator
import io.nekohasekai.libbox.SystemProxyStatus
import io.nekohasekai.libbox.TunOptions
import io.nekohasekai.libbox.WIFIState
import kotlinx.coroutines.CoroutineScope
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.SupervisorJob
import kotlinx.coroutines.cancel
import kotlinx.coroutines.launch
import java.io.File
import java.net.Inet6Address
import java.net.InetAddress
import java.net.InetSocketAddress
import java.net.InterfaceAddress
import java.net.NetworkInterface
import io.nekohasekai.libbox.NetworkInterface as LibboxNetworkInterface

class YunSuoVpnService : VpnService(), PlatformInterface, CommandServerHandler {
    companion object {
        private const val TAG = "YunSuoVpnService"
        const val ACTION_START = "dev.mynet.yunsuo.START_VPN"
        const val ACTION_STOP = "dev.mynet.yunsuo.STOP_VPN"
        const val EXTRA_CONFIG_JSON = "config_json"
        const val EXTRA_PROFILE_NAME = "profile_name"
        private const val CHANNEL_ID = "yunsuo_vpn"
        private const val NOTIFICATION_ID = 1001

        @Volatile
        private var libboxInitialized = false

        fun ensureLibboxSetup(context: Context) {
            if (libboxInitialized) return
            synchronized(this) {
                if (libboxInitialized) return
                val baseDir = File(context.filesDir, "sing-box").apply { mkdirs() }
                val workDir = File(baseDir, "working").apply { mkdirs() }
                val tempDir = File(context.cacheDir, "sing-box-tmp").apply { mkdirs() }
                val options = SetupOptions().apply {
                    basePath = baseDir.absolutePath
                    workingPath = workDir.absolutePath
                    tempPath = tempDir.absolutePath
                    fixAndroidStack = true
                    logMaxLines = 300
                    crashReportSource = "android"
                }
                Libbox.setup(options)
                libboxInitialized = true
            }
        }
    }

    private val serviceScope = CoroutineScope(SupervisorJob() + Dispatchers.IO)
    private val networkThread by lazy {
        HandlerThread("yunsuo-net-monitor").apply { start() }
    }
    private val networkHandler by lazy { Handler(networkThread.looper) }
    private var commandServer: CommandServer? = null
    private var tunFd: ParcelFileDescriptor? = null
    private var defaultCallback: ConnectivityManager.NetworkCallback? = null
    @Volatile
    private var currentUnderlyingNetwork: Network? = null

    private val connectivity by lazy {
        getSystemService(Context.CONNECTIVITY_SERVICE) as ConnectivityManager
    }
    private val notificationManager by lazy {
        getSystemService(Context.NOTIFICATION_SERVICE) as NotificationManager
    }

    override fun onStartCommand(intent: Intent?, flags: Int, startId: Int): Int {
        when (intent?.action) {
            ACTION_STOP -> {
                stopVpnInternal(null)
                return START_NOT_STICKY
            }
            ACTION_START, null -> {
                val configJson = intent?.getStringExtra(EXTRA_CONFIG_JSON) ?: ""
                val profileName = intent?.getStringExtra(EXTRA_PROFILE_NAME) ?: "云梭 VPN"
                if (configJson.isBlank()) {
                    stopVpnInternal("缺少 VPN 配置")
                    return START_NOT_STICKY
                }
                startForegroundNotification(profileName)
                serviceScope.launch {
                    startCore(configJson, profileName)
                }
                return START_STICKY
            }
        }
        return START_NOT_STICKY
    }

    override fun onRevoke() {
        stopVpnInternal("系统已撤回 VPN 权限")
    }

    override fun onDestroy() {
        stopVpnInternal(null)
        serviceScope.cancel()
        runCatching { networkThread.quitSafely() }
        super.onDestroy()
    }

    private fun startCore(configJson: String, profileName: String) {
        try {
            ensureLibboxSetup(applicationContext)
            closeCoreLocked()
            currentUnderlyingNetwork = findPhysicalInternetNetwork()

            val server = Libbox.newCommandServer(this, this)
            server.start()
            server.startOrReloadService(configJson, OverrideOptions())
            commandServer = server
            VpnStateBus.updateState(running = true, error = null, profileName = profileName)
            VpnStateBus.emitLog("Android VPN 已启动：$profileName")
        } catch (e: Exception) {
            Log.e(TAG, "Failed to start libbox service", e)
            stopVpnInternal(e.message ?: "启动 sing-box VPN 失败")
        }
    }

    private fun stopVpnInternal(error: String?) {
        closeCoreLocked()
        VpnStateBus.updateState(running = false, error = error)
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.N) {
            stopForeground(STOP_FOREGROUND_REMOVE)
        } else {
            @Suppress("DEPRECATION")
            stopForeground(true)
        }
        stopSelf()
    }

    @Synchronized
    private fun closeCoreLocked() {
        defaultCallback?.let { cb ->
            runCatching { connectivity.unregisterNetworkCallback(cb) }
            defaultCallback = null
        }
        commandServer?.let { server ->
            runCatching { server.closeService() }
            runCatching { server.close() }
            commandServer = null
        }
        tunFd?.let { pfd ->
            runCatching { pfd.close() }
            tunFd = null
        }
    }

    private fun startForegroundNotification(profileName: String) {
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) {
            val channel = NotificationChannel(
                CHANNEL_ID,
                "云梭 VPN 服务",
                NotificationManager.IMPORTANCE_LOW,
            )
            notificationManager.createNotificationChannel(channel)
        }

        val launchIntent = Intent(this, MainActivity::class.java).apply {
            flags = Intent.FLAG_ACTIVITY_SINGLE_TOP or Intent.FLAG_ACTIVITY_CLEAR_TOP
        }
        val contentPending = PendingIntent.getActivity(
            this,
            0,
            launchIntent,
            PendingIntent.FLAG_UPDATE_CURRENT or PendingIntent.FLAG_IMMUTABLE,
        )

        val stopIntent = Intent(this, YunSuoVpnService::class.java).apply {
            action = ACTION_STOP
        }
        val stopPending = PendingIntent.getService(
            this,
            1,
            stopIntent,
            PendingIntent.FLAG_UPDATE_CURRENT or PendingIntent.FLAG_IMMUTABLE,
        )

        val notification = NotificationCompat.Builder(this, CHANNEL_ID)
            .setSmallIcon(R.mipmap.ic_launcher)
            .setContentTitle("云梭正在运行")
            .setContentText("当前节点：$profileName")
            .setOngoing(true)
            .setOnlyAlertOnce(true)
            .setContentIntent(contentPending)
            .addAction(0, "断开", stopPending)
            .build()

        ServiceCompat.startForeground(
            this,
            NOTIFICATION_ID,
            notification,
            if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.UPSIDE_DOWN_CAKE) {
                ServiceInfo.FOREGROUND_SERVICE_TYPE_SPECIAL_USE
            } else {
                0
            },
        )
    }

    // === libbox.PlatformInterface ===

    override fun localDNSTransport(): LocalDNSTransport? = null

    override fun usePlatformAutoDetectInterfaceControl(): Boolean = true

    override fun autoDetectInterfaceControl(fd: Int) {
        if (!protect(fd)) {
            Log.w(TAG, "protect(fd=$fd) returned false")
        }
    }

    override fun openTun(options: TunOptions): Int {
        if (prepare(this) != null) {
            error("android: missing vpn permission")
        }
        val builder = Builder()
            .setSession("云梭")
            .setMtu(options.mtu)
            .allowBypass()

        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.Q) {
            builder.setMetered(false)
        }

        val inet4Address = options.inet4Address
        while (inet4Address.hasNext()) {
            val address = inet4Address.next()
            builder.addAddress(address.address(), address.prefix())
        }

        val inet6Address = options.inet6Address
        while (inet6Address.hasNext()) {
            val address = inet6Address.next()
            builder.addAddress(address.address(), address.prefix())
        }

        if (options.autoRoute) {
            if (options.dnsMode.value != Libbox.DNSModeDisabled) {
                val dnsServers = options.dnsServerAddress
                while (dnsServers.hasNext()) {
                    builder.addDnsServer(dnsServers.next())
                }
            }

            if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.TIRAMISU) {
                val inet4RouteAddress = options.inet4RouteAddress
                if (inet4RouteAddress.hasNext()) {
                    while (inet4RouteAddress.hasNext()) {
                        builder.addRoute(inet4RouteAddress.next().toIpPrefix())
                    }
                } else if (options.inet4Address.hasNext()) {
                    builder.addRoute("0.0.0.0", 0)
                }

                val inet6RouteAddress = options.inet6RouteAddress
                if (inet6RouteAddress.hasNext()) {
                    while (inet6RouteAddress.hasNext()) {
                        builder.addRoute(inet6RouteAddress.next().toIpPrefix())
                    }
                } else if (options.inet6Address.hasNext()) {
                    builder.addRoute("::", 0)
                }

                val inet4Exclude = options.inet4RouteExcludeAddress
                while (inet4Exclude.hasNext()) {
                    builder.excludeRoute(inet4Exclude.next().toIpPrefix())
                }

                val inet6Exclude = options.inet6RouteExcludeAddress
                while (inet6Exclude.hasNext()) {
                    builder.excludeRoute(inet6Exclude.next().toIpPrefix())
                }
            } else {
                val inet4Routes = options.inet4RouteRange
                var hasInet4Route = false
                while (inet4Routes.hasNext()) {
                    hasInet4Route = true
                    val addr = inet4Routes.next()
                    builder.addRoute(addr.address(), addr.prefix())
                }
                if (!hasInet4Route && options.inet4Address.hasNext()) {
                    builder.addRoute("0.0.0.0", 0)
                }
                val inet6Routes = options.inet6RouteRange
                var hasInet6Route = false
                while (inet6Routes.hasNext()) {
                    hasInet6Route = true
                    val addr = inet6Routes.next()
                    builder.addRoute(addr.address(), addr.prefix())
                }
                if (!hasInet6Route && options.inet6Address.hasNext()) {
                    builder.addRoute("::", 0)
                }
            }

            val includePkg = options.includePackage
            var hasIncludes = false
            while (includePkg.hasNext()) {
                hasIncludes = true
                val pkg = includePkg.next()
                runCatching { builder.addAllowedApplication(pkg) }
            }

            if (!hasIncludes) {
                runCatching { builder.addDisallowedApplication(packageName) }
                val excludePkg = options.excludePackage
                while (excludePkg.hasNext()) {
                    val pkg = excludePkg.next()
                    runCatching { builder.addDisallowedApplication(pkg) }
                }
            }
        }

        val pfd = builder.establish() ?: error("android: failed to establish VPN interface")
        tunFd = pfd
        currentUnderlyingNetwork?.let { underlying ->
            runCatching { setUnderlyingNetworks(arrayOf(underlying)) }
        }
        return pfd.fd
    }

    override fun findConnectionOwner(
        ipProtocol: Int,
        sourceAddress: String,
        sourcePort: Int,
        destinationAddress: String,
        destinationPort: Int,
    ): ConnectionOwner {
        if (Build.VERSION.SDK_INT < Build.VERSION_CODES.Q) {
            error("android: connection owner requires API 29+")
        }
        val uid = connectivity.getConnectionOwnerUid(
            ipProtocol,
            InetSocketAddress(sourceAddress, sourcePort),
            InetSocketAddress(destinationAddress, destinationPort),
        )
        if (uid == Process.INVALID_UID) {
            error("android: connection owner not found")
        }
        val packages = packageManager.getPackagesForUid(uid)?.toList().orEmpty()
        return ConnectionOwner().apply {
            userId = uid
            userName = packages.firstOrNull() ?: ""
            setAndroidPackageNames(SimpleStringIterator(packages))
        }
    }

    override fun startDefaultInterfaceMonitor(listener: InterfaceUpdateListener?) {
        if (listener == null) return
        val callback = object : ConnectivityManager.NetworkCallback() {
            override fun onAvailable(network: Network) {
                notifyInterface(network, listener)
            }

            override fun onCapabilitiesChanged(
                network: Network,
                networkCapabilities: NetworkCapabilities,
            ) {
                if (networkCapabilities.hasTransport(NetworkCapabilities.TRANSPORT_VPN)) {
                    return
                }
                notifyInterface(network, listener)
            }

            override fun onLost(network: Network) {
                val fallback = findPhysicalInternetNetwork()
                if (fallback != null) {
                    notifyInterface(fallback, listener)
                } else {
                    currentUnderlyingNetwork = null
                    runCatching { setUnderlyingNetworks(null) }
                    listener.updateDefaultInterface("", -1, false, false)
                }
            }
        }
        defaultCallback = callback
        val request = NetworkRequest.Builder()
            .addCapability(NetworkCapabilities.NET_CAPABILITY_INTERNET)
            .addCapability(NetworkCapabilities.NET_CAPABILITY_NOT_VPN)
            .addCapability(NetworkCapabilities.NET_CAPABILITY_NOT_RESTRICTED)
            .build()
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.S) {
            connectivity.registerBestMatchingNetworkCallback(request, callback, networkHandler)
        } else if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.P) {
            runCatching {
                connectivity.requestNetwork(request, callback, networkHandler)
            }.onFailure {
                connectivity.registerNetworkCallback(request, callback, networkHandler)
            }
        } else if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) {
            connectivity.registerNetworkCallback(request, callback, networkHandler)
        } else {
            connectivity.registerNetworkCallback(request, callback)
        }
        val initial = currentUnderlyingNetwork?.takeIf { isUsablePhysicalNetwork(it) }
            ?: findPhysicalInternetNetwork()
        initial?.let { notifyInterface(it, listener) }
    }

    private fun resolveInterfaceIndex(ifName: String): Int {
        val osIndex = runCatching { Os.if_nametoindex(ifName) }.getOrDefault(0)
        if (osIndex > 0) return osIndex
        val javaIndex = runCatching { NetworkInterface.getByName(ifName)?.index ?: 0 }.getOrDefault(0)
        return if (javaIndex > 0) javaIndex else -1
    }

    private fun isUsablePhysicalNetwork(network: Network?): Boolean {
        network ?: return false
        val caps = connectivity.getNetworkCapabilities(network) ?: return false
        if (!caps.hasCapability(NetworkCapabilities.NET_CAPABILITY_INTERNET)) return false
        if (caps.hasTransport(NetworkCapabilities.TRANSPORT_VPN)) return false
        return connectivity.getLinkProperties(network)?.interfaceName != null
    }

    private fun findPhysicalInternetNetwork(): Network? {
        val active = connectivity.activeNetwork
        if (isUsablePhysicalNetwork(active)) return active
        val candidates = connectivity.allNetworks.filter { isUsablePhysicalNetwork(it) }
        return candidates.firstOrNull { net ->
            connectivity.getNetworkCapabilities(net)
                ?.hasCapability(NetworkCapabilities.NET_CAPABILITY_VALIDATED) == true
        } ?: candidates.firstOrNull()
    }

    private fun notifyInterface(network: Network, listener: InterfaceUpdateListener) {
        val caps = connectivity.getNetworkCapabilities(network) ?: return
        if (!caps.hasCapability(NetworkCapabilities.NET_CAPABILITY_INTERNET) ||
            caps.hasTransport(NetworkCapabilities.TRANSPORT_VPN)
        ) {
            return
        }
        for (attempt in 0 until 5) {
            val linkProperties = connectivity.getLinkProperties(network)
            val ifName = linkProperties?.interfaceName
            if (!ifName.isNullOrBlank()) {
                val ifIndex = resolveInterfaceIndex(ifName)
                if (ifIndex > 0) {
                    val isExpensive = !caps.hasCapability(NetworkCapabilities.NET_CAPABILITY_NOT_METERED)
                    currentUnderlyingNetwork = network
                    runCatching { setUnderlyingNetworks(arrayOf(network)) }
                    VpnStateBus.emitLog("默认物理网卡：$ifName (index=$ifIndex)")
                    listener.updateDefaultInterface(ifName, ifIndex, isExpensive, false)
                    return
                }
            }
            if (attempt < 4) {
                runCatching { Thread.sleep(50) }
            }
        }
    }

    override fun closeDefaultInterfaceMonitor(listener: InterfaceUpdateListener?) {
        defaultCallback?.let { cb ->
            runCatching { connectivity.unregisterNetworkCallback(cb) }
            defaultCallback = null
        }
    }

    override fun getInterfaces(): NetworkInterfaceIterator {
        val networks = connectivity.allNetworks
        val sysInterfaces = runCatching { NetworkInterface.getNetworkInterfaces()?.toList().orEmpty() }
            .getOrDefault(emptyList())
        val result = mutableListOf<LibboxNetworkInterface>()
        for (network in networks) {
            val lp = connectivity.getLinkProperties(network) ?: continue
            val caps = connectivity.getNetworkCapabilities(network) ?: continue
            if (caps.hasTransport(NetworkCapabilities.TRANSPORT_VPN)) continue
            val ifName = lp.interfaceName ?: continue
            val ifIndex = resolveInterfaceIndex(ifName)
            if (ifIndex <= 0) continue
            val sysIf = sysInterfaces.find { it.name == ifName }

            val cidrList = lp.linkAddresses.mapNotNull { it.toCidr() }.ifEmpty {
                sysIf?.interfaceAddresses?.map { it.toCidr() }.orEmpty()
            }
            val mtuValue = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.Q && lp.mtu > 0) {
                lp.mtu
            } else {
                runCatching { sysIf?.mtu ?: 1500 }.getOrDefault(1500)
            }

            val iface = LibboxNetworkInterface().apply {
                name = ifName
                index = ifIndex
                mtu = mtuValue
                type = when {
                    caps.hasTransport(NetworkCapabilities.TRANSPORT_WIFI) -> Libbox.InterfaceTypeWIFI
                    caps.hasTransport(NetworkCapabilities.TRANSPORT_CELLULAR) -> Libbox.InterfaceTypeCellular
                    caps.hasTransport(NetworkCapabilities.TRANSPORT_ETHERNET) -> Libbox.InterfaceTypeEthernet
                    else -> Libbox.InterfaceTypeOther
                }
                dnsServer = SimpleStringIterator(
                    lp.dnsServers.mapNotNull { it.hostAddress },
                )
                gateway = SimpleStringIterator(
                    lp.routes
                        .filter { it.destination.prefixLength == 0 }
                        .mapNotNull { it.gateway }
                        .filterNot { it.isAnyLocalAddress }
                        .mapNotNull { it.hostAddress },
                )
                addresses = SimpleStringIterator(cidrList)
                var flags = 0
                if (caps.hasCapability(NetworkCapabilities.NET_CAPABILITY_INTERNET)) {
                    flags = flags or OsConstants.IFF_UP or OsConstants.IFF_RUNNING
                }
                if (sysIf != null) {
                    if (sysIf.isLoopback) flags = flags or OsConstants.IFF_LOOPBACK
                    if (sysIf.isPointToPoint) flags = flags or OsConstants.IFF_POINTOPOINT
                    if (runCatching { sysIf.supportsMulticast() }.getOrDefault(false)) {
                        flags = flags or OsConstants.IFF_MULTICAST
                    }
                }
                this.flags = flags
                metered = !caps.hasCapability(NetworkCapabilities.NET_CAPABILITY_NOT_METERED)
            }
            result.add(iface)
        }
        return SimpleInterfaceIterator(result.iterator())
    }

    override fun underNetworkExtension(): Boolean = false
    override fun underAppStore(): Boolean = false
    override fun includeAllNetworks(): Boolean = false
    override fun readWIFIState(): WIFIState? = null
    override fun clearDNSCache() {}
    override fun sendNotification(notification: LibboxNotification?) {}
    override fun cancelNotification(identifier: String?, typeID: Int) {}
    override fun startNeighborMonitor(listener: NeighborUpdateListener?) {}
    override fun closeNeighborMonitor(listener: NeighborUpdateListener?) {}
    override fun registerMyInterface(name: String?) {}
    override fun usePlatformShell(): Boolean = false
    override fun checkPlatformShell() {
        error("not supported")
    }
    override fun openShellSession(
        user: PlatformUser?,
        command: String?,
        environ: StringIterator?,
        term: String?,
        rows: Int,
        cols: Int,
    ): ShellSession {
        error("not supported")
    }
    override fun lookupUser(username: String?): PlatformUser {
        error("not supported")
    }
    override fun lookupSFTPServer(): String {
        error("not supported")
    }
    override fun readSystemSSHHostKey(): String {
        error("not supported")
    }
    override fun tailscaleHostname(): String = Build.MODEL ?: "android"
    override fun usePlatformBridge(): Boolean = false
    override fun createBridge(options: BridgeOptions?): BridgeSession {
        error("not supported")
    }

    // === libbox.CommandServerHandler ===

    override fun serviceStop() {
        stopVpnInternal(null)
    }

    override fun serviceReload() {}

    override fun getSystemProxyStatus(): SystemProxyStatus {
        return SystemProxyStatus().apply {
            available = false
            enabled = false
        }
    }

    override fun setSystemProxyEnabled(enabled: Boolean) {}

    override fun triggerNativeCrash() {}

    override fun writeDebugMessage(message: String?) {
        if (!message.isNullOrBlank()) {
            Log.d(TAG, message)
            VpnStateBus.emitLog(message)
        }
    }

    override fun connectSSHAgent(): Int = -1

    private fun RoutePrefix.toIpPrefix(): IpPrefix {
        return IpPrefix(InetAddress.getByName(address()), prefix())
    }

    private fun LinkAddress.toCidr(): String? {
        val addr = address ?: return null
        val host = if (addr is Inet6Address) {
            Inet6Address.getByAddress(addr.address).hostAddress
        } else {
            addr.hostAddress
        } ?: return null
        return "$host/$prefixLength"
    }

    private fun InterfaceAddress.toCidr(): String {
        return if (address is Inet6Address) {
            "${Inet6Address.getByAddress(address.address).hostAddress}/$networkPrefixLength"
        } else {
            "${address.hostAddress}/$networkPrefixLength"
        }
    }

    private class SimpleStringIterator(private val items: List<String>) : StringIterator {
        private var index = 0
        override fun len(): Int = items.size
        override fun hasNext(): Boolean = index < items.size
        override fun next(): String = items[index++]
    }

    private class SimpleInterfaceIterator(
        private val iterator: Iterator<LibboxNetworkInterface>,
    ) : NetworkInterfaceIterator {
        override fun hasNext(): Boolean = iterator.hasNext()
        override fun next(): LibboxNetworkInterface = iterator.next()
    }
}
