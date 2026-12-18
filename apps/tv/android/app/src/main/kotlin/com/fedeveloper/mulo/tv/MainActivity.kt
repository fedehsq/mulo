package com.fedeveloper.mulo.tv

import android.net.wifi.WifiManager
import io.flutter.embedding.android.FlutterActivity

// The MulticastLock, held while the app is in the foreground: many Wi-Fi
// drivers drop multicast without it, and the mDNS search for a phone that
// changed address (`PhoneDiscoveryService`) would see nothing. No channel to
// Dart: the search runs only with the app in front, and a TV is plugged into
// the mains (docs/plans/tv_app.md, "Native pieces"). On Ethernet it is harmless.
class MainActivity : FlutterActivity() {
    private var multicastLock: WifiManager.MulticastLock? = null

    override fun onStart() {
        super.onStart()
        // `as?`: a TV without Wi-Fi (on a cable; the manifest allows it) has no
        // such service, and a hard cast would crash it at start. There the lock
        // is not needed.
        val wifi = applicationContext.getSystemService(WIFI_SERVICE) as? WifiManager
        multicastLock = wifi?.createMulticastLock("mulo_tv_mdns")?.apply {
            // One acquire per onStart, one release per onStop: without reference
            // counting, an extra release does not throw.
            setReferenceCounted(false)
            acquire()
        }
    }

    override fun onStop() {
        multicastLock?.release()
        multicastLock = null
        super.onStop()
    }
}
