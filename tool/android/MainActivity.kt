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
import android.bluetooth.BluetoothSocket
import java.io.IOException
import java.util.UUID
import java.util.concurrent.Executors

/**
 * Busca impresoras Brother RJ cercanas y las vincula sin salir de la app.
 * Android muestra su propia ventana para confirmar el vínculo (o pedir PIN).
 */
class MainActivity : FlutterActivity() {
    private val handler = Handler(Looper.getMainLooper())
    private val modelos = listOf("RJ-4030", "RJ-4230B")

    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        abrir = MethodChannel(flutterEngine.dartExecutor.binaryMessenger, "cabprint/abrir").also {
            it.setMethodCallHandler { call, result ->
                if (call.method == "inicial") {
                    val r = archivoDe(intent)
                    intent = Intent() // que no se imprima otra vez al volver
                    result.success(r)
                } else result.notImplemented()
            }
        }
        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, "cabprint/bluetooth")
            .setMethodCallHandler { call, result ->
                when (call.method) {
                    "sdk" -> result.success(Build.VERSION.SDK_INT)
                    "buscar" -> buscar(call.argument<Int>("segundos") ?: 12, result)
                    "vincular" -> vincular(call.argument<String>("mac") ?: "", result)
                    "emparejadas" -> emparejadas(result)
                    "estado" -> enHilo(result) { estado(call.argument<String>("mac") ?: "") }
                    "imprimir" -> enHilo(result) {
                        imprimir(call.argument<String>("mac") ?: "", call.argument<ByteArray>("datos") ?: ByteArray(0))
                    }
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

    // ---------- Impresión propia (comandos raster de Brother) ----------

    private val hilo = Executors.newSingleThreadExecutor()
    private val spp = UUID.fromString("00001101-0000-1000-8000-00805F9B34FB")
    private class Fallo(val codigo: String) : Exception(codigo)

    private fun enHilo(result: MethodChannel.Result, f: () -> Any?) {
        hilo.execute {
            try {
                val r = f()
                handler.post { result.success(r) }
            } catch (e: Fallo) {
                handler.post { result.error(e.codigo, null, null) }
            } catch (e: SecurityException) {
                handler.post { result.error("sin_permiso", null, null) }
            } catch (e: Exception) {
                handler.post { result.error("conexion", e.message, null) }
            }
        }
    }

    @SuppressLint("MissingPermission")
    private fun emparejadas(result: MethodChannel.Result) {
        val a = adaptador()
        if (a == null || !a.isEnabled) {
            result.success(ArrayList<Map<String, String>>()); return
        }
        try {
            val lista = a.bondedDevices.filter { d ->
                val n = d.name ?: ""
                modelos.any { n.startsWith(it) } && d.type != BluetoothDevice.DEVICE_TYPE_LE
            }.map { mapOf("nombre" to (it.name ?: ""), "mac" to it.address) }
            result.success(ArrayList(lista))
        } catch (e: SecurityException) {
            result.error("sin_permiso", null, null)
        }
    }

    @SuppressLint("MissingPermission")
    private fun conectar(mac: String): BluetoothSocket {
        val a = adaptador() ?: throw Fallo("sin_bluetooth")
        if (!a.isEnabled) throw Fallo("bluetooth_apagado")
        val d = try { a.getRemoteDevice(mac) } catch (e: IllegalArgumentException) { throw Fallo("direccion") }
        runCatching { a.cancelDiscovery() }
        val s = d.createRfcommSocketToServiceRecord(spp)
        try {
            s.connect()
            return s
        } catch (e: IOException) {
            runCatching { s.close() }
        }
        val s2 = d.createInsecureRfcommSocketToServiceRecord(spp)
        try {
            s2.connect()
        } catch (e: IOException) {
            runCatching { s2.close() }
            throw Fallo("conexion")
        }
        return s2
    }

    /** Lee respuestas de estado (32 bytes, empiezan por 80 20 42) hasta [hasta] o el tiempo. */
    private fun leerEstados(s: BluetoothSocket, ms: Long, hasta: (ByteArray) -> Boolean): ByteArray? {
        val ent = s.inputStream
        val buf = java.io.ByteArrayOutputStream()
        val fin = System.currentTimeMillis() + ms
        var ultimo: ByteArray? = null
        while (System.currentTimeMillis() < fin) {
            if (ent.available() > 0) {
                val b = ByteArray(ent.available())
                val n = ent.read(b)
                if (n > 0) buf.write(b, 0, n)
                var datos = buf.toByteArray()
                var i = 0
                while (datos.size - i >= 32) {
                    if (datos[i] == 0x80.toByte() && datos[i + 1] == 0x20.toByte() && datos[i + 2] == 0x42.toByte()) {
                        val p = datos.copyOfRange(i, i + 32)
                        ultimo = p
                        i += 32
                        if (hasta(p)) return p
                    } else i++
                }
                buf.reset(); buf.write(datos, i, datos.size - i)
            } else Thread.sleep(40)
        }
        return ultimo
    }

    private fun preparar(s: BluetoothSocket): ByteArray? {
        val sal = s.outputStream
        sal.write(ByteArray(350)) // invalidar
        sal.write(byteArrayOf(0x1B, 0x40)) // inicializar
        sal.write(byteArrayOf(0x1B, 0x69, 0x53)) // pedir estado
        sal.flush()
        return leerEstados(s, 6000) { true }
    }

    private fun estado(mac: String): ByteArray {
        val s = conectar(mac)
        try {
            return preparar(s) ?: throw Fallo("timeout")
        } finally {
            runCatching { s.close() }
        }
    }

    private fun imprimir(mac: String, datos: ByteArray): Map<String, Any?> {
        val s = conectar(mac)
        try {
            val antes = preparar(s) ?: throw Fallo("timeout")
            if (antes[8].toInt() != 0 || antes[9].toInt() != 0 || antes[11] == 0x4B.toByte()) {
                return mapOf("antes" to antes)
            }
            try {
                val sal = s.outputStream
                var i = 0
                while (i < datos.size) {
                    val n = minOf(4096, datos.size - i)
                    sal.write(datos, i, n)
                    i += n
                }
                sal.flush()
            } catch (e: IOException) {
                throw Fallo("enviado")
            }
            // Espera "impresión terminada" (01) o "error" (02), hasta 2 minutos.
            val fin = try {
                leerEstados(s, 120_000) { it[18] == 0x01.toByte() || it[18] == 0x02.toByte() }
            } catch (e: IOException) { null }
            // Si la impresora no avisa, se da tiempo a que termine antes de cortar.
            if (fin == null) Thread.sleep(3000)
            return mapOf("antes" to null, "fin" to fin)
        } finally {
            runCatching { s.close() }
        }
    }

    // ---------- "Abrir con…" (ACTION_VIEW) ----------

    private var abrir: MethodChannel? = null

    override fun onNewIntent(nuevo: Intent) {
        super.onNewIntent(nuevo)
        val ruta = archivoDe(nuevo) ?: return
        abrir?.invokeMethod("abrir", ruta)
    }

    /** Copia el PDF que otra app pide abrir a la caché y devuelve su ruta. */
    private fun archivoDe(i: Intent?): String? {
        if (i?.action != Intent.ACTION_VIEW) return null
        val uri = i.data ?: return null
        return try {
            val f = java.io.File(cacheDir, "abierto_${System.currentTimeMillis()}.pdf")
            contentResolver.openInputStream(uri)?.use { ent ->
                f.outputStream().use { ent.copyTo(it) }
            } ?: return null
            f.absolutePath
        } catch (e: Exception) {
            null
        }
    }
}
