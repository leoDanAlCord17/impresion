package com.ctcservicios.impresion_ctc

import android.annotation.SuppressLint
import android.bluetooth.BluetoothAdapter
import android.bluetooth.BluetoothDevice
import android.bluetooth.BluetoothManager
import android.content.BroadcastReceiver
import android.content.Context
import android.content.Intent
import android.content.IntentFilter
import android.os.Build
import android.os.Handler
import android.os.Looper
import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel

/**
 * Busca impresoras Brother RJ cercanas y las vincula sin salir de la app.
 * Android muestra su propia ventana para confirmar el vínculo (o pedir PIN).
 */
class MainActivity : FlutterActivity() {
    private val handler = Handler(Looper.getMainLooper())
    private val modelos = listOf("RJ-4030", "RJ-4230B")

    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, "cabprint/bluetooth")
            .setMethodCallHandler { call, result ->
                when (call.method) {
                    "sdk" -> result.success(Build.VERSION.SDK_INT)
                    "buscar" -> buscar(call.argument<Int>("segundos") ?: 12, result)
                    "vincular" -> vincular(call.argument<String>("mac") ?: "", result)
                    else -> result.notImplemented()
                }
            }
    }

    private fun adaptador(): BluetoothAdapter? =
        (getSystemService(Context.BLUETOOTH_SERVICE) as? BluetoothManager)?.adapter

    private fun registrar(r: BroadcastReceiver, f: IntentFilter) {
        if (Build.VERSION.SDK_INT >= 33) {
            registerReceiver(r, f, Context.RECEIVER_EXPORTED)
        } else {
            registerReceiver(r, f)
        }
    }

    private fun dispositivo(i: Intent): BluetoothDevice? =
        if (Build.VERSION.SDK_INT >= 33) {
            i.getParcelableExtra(BluetoothDevice.EXTRA_DEVICE, BluetoothDevice::class.java)
        } else {
            @Suppress("DEPRECATION")
            i.getParcelableExtra(BluetoothDevice.EXTRA_DEVICE)
        }

    @SuppressLint("MissingPermission")
    private fun buscar(segundos: Int, result: MethodChannel.Result) {
        val a = adaptador()
        if (a == null) {
            result.error("sin_bluetooth", null, null); return
        }
        if (!a.isEnabled) {
            result.error("bluetooth_apagado", null, null); return
        }
        val encontrados = LinkedHashMap<String, Map<String, Any>>()
        val receptor = object : BroadcastReceiver() {
            override fun onReceive(c: Context, i: Intent) {
                if (i.action != BluetoothDevice.ACTION_FOUND) return
                val d = dispositivo(i) ?: return
                val nombre = try { d.name } catch (e: SecurityException) { null }
                    ?: i.getStringExtra(BluetoothDevice.EXTRA_NAME) ?: return
                if (modelos.none { nombre.startsWith(it) }) return
                // La RJ-4230B anuncia dos direcciones: Bluetooth clásico y
                // Bluetooth Low Energy. Solo sirve la clásica para imprimir.
                val tipo = try { d.type } catch (e: SecurityException) { BluetoothDevice.DEVICE_TYPE_UNKNOWN }
                if (tipo == BluetoothDevice.DEVICE_TYPE_LE) return
                val emparejada = try { d.bondState == BluetoothDevice.BOND_BONDED } catch (e: SecurityException) { false }
                encontrados[d.address] = mapOf("nombre" to nombre, "mac" to d.address, "emparejada" to emparejada)
            }
        }
        registrar(receptor, IntentFilter(BluetoothDevice.ACTION_FOUND))
        try {
            if (a.isDiscovering) a.cancelDiscovery()
            if (!a.startDiscovery()) {
                runCatching { unregisterReceiver(receptor) }
                result.error("no_busca", null, null); return
            }
        } catch (e: SecurityException) {
            runCatching { unregisterReceiver(receptor) }
            result.error("sin_permiso", null, null); return
        }
        handler.postDelayed({
            runCatching { a.cancelDiscovery() }
            runCatching { unregisterReceiver(receptor) }
            result.success(ArrayList(encontrados.values))
        }, segundos * 1000L)
    }

    @SuppressLint("MissingPermission")
    private fun vincular(mac: String, result: MethodChannel.Result) {
        val a = adaptador()
        if (a == null) {
            result.error("sin_bluetooth", null, null); return
        }
        val d = try { a.getRemoteDevice(mac) } catch (e: IllegalArgumentException) {
            result.error("direccion", null, null); return
        }
        try {
            if (d.bondState == BluetoothDevice.BOND_BONDED) {
                result.success(true); return
            }
            runCatching { a.cancelDiscovery() }
            var respondido = false
            lateinit var receptor: BroadcastReceiver
            fun fin(ok: Boolean) {
                if (respondido) return
                respondido = true
                runCatching { unregisterReceiver(receptor) }
                result.success(ok)
            }
            receptor = object : BroadcastReceiver() {
                override fun onReceive(c: Context, i: Intent) {
                    if (dispositivo(i)?.address != mac) return
                    when (i.getIntExtra(BluetoothDevice.EXTRA_BOND_STATE, -1)) {
                        BluetoothDevice.BOND_BONDED -> fin(true)
                        BluetoothDevice.BOND_NONE -> fin(false)
                    }
                }
            }
            registrar(receptor, IntentFilter(BluetoothDevice.ACTION_BOND_STATE_CHANGED))
            if (!d.createBond()) {
                fin(false); return
            }
            // Si nadie responde a la ventana de Android en 90 s, se da por fallido.
            handler.postDelayed({
                val ok = runCatching { d.bondState == BluetoothDevice.BOND_BONDED }.getOrDefault(false)
                fin(ok)
            }, 90_000L)
        } catch (e: SecurityException) {
            result.error("sin_permiso", null, null)
        }
    }
}
