import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:permission_handler/permission_handler.dart';

import 'estilo.dart';

const _canal = MethodChannel('cabprint/bluetooth');

class _Encontrada {
  _Encontrada(this.nombre, this.mac, this.emparejada);
  final String nombre;
  final String mac;
  bool emparejada;

  /// "RJ-4030_1234" → "1234": lo que el conductor compara con la etiqueta.
  /// Algunas se llaman "RJ-40303517" (sin guion bajo): últimos 4 caracteres.
  String get digitos {
    final i = nombre.lastIndexOf('_');
    if (i >= 0) return nombre.substring(i + 1);
    return nombre.length > 4 ? nombre.substring(nombre.length - 4) : nombre;
  }
}

/// Pantalla para buscar impresoras cercanas y vincularlas sin ir a Ajustes.
/// Devuelve true si se vinculó alguna.
class PantallaVincular extends StatefulWidget {
  const PantallaVincular({super.key});

  @override
  State<PantallaVincular> createState() => _PantallaVincularState();
}

class _PantallaVincularState extends State<PantallaVincular> {
  List<_Encontrada> _lista = [];
  bool _buscando = false;
  bool _buscado = false;
  String? _vinculando; // MAC en curso
  bool _algunaVinculada = false;
  String? _aviso;

  @override
  void initState() {
    super.initState();
    _buscar();
  }

  Future<bool> _permisos() async {
    var sdk = 31;
    try {
      sdk = await _canal.invokeMethod<int>('sdk') ?? 31;
    } catch (_) {}
    final pedir = [Permission.bluetoothScan, Permission.bluetoothConnect];
    if (sdk <= 30) pedir.add(Permission.locationWhenInUse);
    final r = await pedir.request();
    if (r.values.any((s) => !s.isGranted)) {
      _avisar(sdk <= 30
          ? 'Para buscar impresoras hacen falta los permisos de Bluetooth y de ubicación. Actívalos en Ajustes → Aplicaciones → CabPrint → Permisos.'
          : 'Falta el permiso "Dispositivos cercanos". Actívalo en Ajustes → Aplicaciones → CabPrint → Permisos.');
      return false;
    }
    if (sdk <= 30 &&
        !(await Permission.locationWhenInUse.serviceStatus.isEnabled)) {
      _avisar(
          'En este móvil hay que tener la ubicación activada para buscar impresoras. Actívala en el panel de arriba y vuelve a buscar.');
      return false;
    }
    return true;
  }

  void _avisar(String m) {
    if (mounted) setState(() => _aviso = m);
  }

  Future<void> _buscar() async {
    if (_buscando) return;
    setState(() {
      _aviso = null;
      _buscando = true;
    });
    try {
      if (!await _permisos()) return;
      final res = await _canal
          .invokeListMethod<Map>('buscar', {'segundos': 12}) ??
          const [];
      // Una sola tarjeta por impresora (mismo nombre), prefiriendo la ya vinculada.
      final porNombre = <String, _Encontrada>{};
      for (final m in res) {
        final e = _Encontrada('${m['nombre']}', '${m['mac']}', m['emparejada'] == true);
        final previa = porNombre[e.nombre];
        if (previa == null || (!previa.emparejada && e.emparejada)) {
          porNombre[e.nombre] = e;
        }
      }
      _lista = porNombre.values.toList();
      _buscado = true;
      if (_lista.isEmpty) {
        _avisar(
            'No se encontró ninguna impresora. Comprueba que está encendida, con el Bluetooth activo y sin otro móvil conectado, y vuelve a buscar.');
      }
    } on PlatformException catch (e) {
      _avisar(_traducir(e.code));
    } catch (_) {
      _avisar('No se pudo buscar. Vuelve a intentarlo.');
    } finally {
      if (mounted) setState(() => _buscando = false);
    }
  }

  Future<void> _vincular(_Encontrada imp) async {
    setState(() {
      _aviso = null;
      _vinculando = imp.mac;
    });
    try {
      final ok = await _canal.invokeMethod<bool>('vincular', {'mac': imp.mac});
      if (ok == true) {
        imp.emparejada = true;
        _algunaVinculada = true;
      } else {
        _avisar(
            'No se vinculó. Si Android te pidió un PIN, prueba con 0000 o con los 4 últimos dígitos del número de serie.');
      }
    } on PlatformException catch (e) {
      _avisar(_traducir(e.code));
    } catch (_) {
      _avisar('No se pudo vincular. Vuelve a intentarlo.');
    } finally {
      if (mounted) setState(() => _vinculando = null);
    }
  }

  String _traducir(String codigo) => switch (codigo) {
        'bluetooth_apagado' =>
          'El Bluetooth del móvil está apagado. Actívalo y vuelve a buscar.',
        'sin_bluetooth' => 'Este móvil no tiene Bluetooth.',
        'sin_permiso' =>
          'Falta un permiso. Actívalo en Ajustes → Aplicaciones → CabPrint → Permisos.',
        _ => 'Algo falló con el Bluetooth. Apágalo y enciéndelo, y vuelve a intentarlo.',
      };

  @override
  Widget build(BuildContext context) {
    return PopScope(
      canPop: false,
      onPopInvokedWithResult: (hecho, _) {
        if (!hecho) Navigator.pop(context, _algunaVinculada);
      },
      child: Scaffold(
        appBar: AppBar(title: Text('Vincular impresora', style: estiloTitular(22))),
        body: SafeArea(
          child: ListView(
            padding: const EdgeInsets.fromLTRB(16, 8, 22, 24),
            children: [
              const Text(
                'Enciende la impresora y su Bluetooth. Toca la tuya: sus 4 últimos números deben coincidir con la etiqueta de la impresora.',
                style: TextStyle(fontSize: 16, height: 1.4),
              ),
              const SizedBox(height: 18),
              if (_buscando)
                const Bloque(
                  sombra: 4,
                  padding: EdgeInsets.all(14),
                  child: Row(
                    children: [
                      SizedBox(
                        width: 24,
                        height: 24,
                        child: CircularProgressIndicator(strokeWidth: 3),
                      ),
                      SizedBox(width: 14),
                      Expanded(
                        child: Text('Buscando impresoras cercanas…',
                            style: TextStyle(
                                fontSize: 16, fontWeight: FontWeight.w700)),
                      ),
                    ],
                  ),
                ),
              for (final imp in _lista) ...[
                Bloque(
                  sombra: 4,
                  padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
                  onTap: imp.emparejada || _vinculando != null || _buscando
                      ? null
                      : () => _vincular(imp),
                  etiqueta: imp.emparejada
                      ? '${imp.nombre}, ya vinculada'
                      : 'Vincular ${imp.nombre}',
                  child: Row(
                    children: [
                      Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(imp.digitos, style: estiloTitular(26)),
                          Text(imp.nombre, style: const TextStyle(fontSize: 14)),
                        ],
                      ),
                      const Spacer(),
                      if (_vinculando == imp.mac)
                        const SizedBox(
                          width: 24,
                          height: 24,
                          child: CircularProgressIndicator(strokeWidth: 3),
                        )
                      else
                        Text(
                          imp.emparejada ? 'VINCULADA ✓' : 'VINCULAR',
                          style: estiloTitular(15,
                              color: imp.emparejada ? verde : tinta),
                        ),
                    ],
                  ),
                ),
                const SizedBox(height: 12),
              ],
              if (_aviso != null) ...[
                const SizedBox(height: 6),
                Bloque(
                  sombra: 4,
                  padding: const EdgeInsets.all(14),
                  child: Row(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      const Icon(Icons.info_outline, size: 26),
                      const SizedBox(width: 12),
                      Expanded(
                        child: Text(_aviso!,
                            style: const TextStyle(fontSize: 16, height: 1.4)),
                      ),
                    ],
                  ),
                ),
              ],
              const SizedBox(height: 24),
              if (_algunaVinculada) ...[
                Boton(
                  texto: 'LISTO',
                  icono: Icons.check,
                  principal: true,
                  onTap: () => Navigator.pop(context, true),
                ),
                const SizedBox(height: 14),
                const Text(
                  'Impresora vinculada. Pulsa LISTO para volver y empezar a imprimir.',
                  textAlign: TextAlign.center,
                  style: TextStyle(fontSize: 16, fontWeight: FontWeight.w700),
                ),
              ]
              else
                Boton(
                  texto: _buscado ? 'BUSCAR OTRA VEZ' : 'BUSCAR',
                  icono: Icons.bluetooth_searching,
                  onTap: _buscando || _vinculando != null ? null : _buscar,
                ),
            ],
          ),
        ),
      ),
    );
  }
}
