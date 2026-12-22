import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:path_provider/path_provider.dart';
import 'package:permission_handler/permission_handler.dart';
import 'package:receive_sharing_intent/receive_sharing_intent.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'ajustes.dart';
import 'estilo.dart';
import 'impresoras.dart';
import 'paginas.dart';
import 'prueba.dart';
import 'vincular.dart';

void main() => runApp(const CabPrintApp());

class CabPrintApp extends StatelessWidget {
  const CabPrintApp({super.key});

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      title: 'CabPrint',
      debugShowCheckedModeBanner: false,
      theme: temaCabPrint(),
      home: const PantallaPrincipal(),
    );
  }
}

/// Estado del último trabajo de impresión.
enum Trabajo { nada, imprimiendo, ok, error }

class PantallaPrincipal extends StatefulWidget {
  const PantallaPrincipal({super.key});

  @override
  State<PantallaPrincipal> createState() => _PantallaPrincipalState();
}

class _PantallaPrincipalState extends State<PantallaPrincipal>
    with WidgetsBindingObserver {
  static const _claveElegida = 'impresora_elegida';
  static const _claveOpciones = 'opciones';
  static const _claveUltimoNombre = 'ultimo_nombre';

  final _servicio = ServicioImpresoras();
  StreamSubscription<List<SharedMediaFile>>? _subCompartir;

  List<ImpresoraRJ> _impresoras = [];
  String? _elegida; // MAC de la impresora seleccionada
  Opciones _opciones = Opciones();
  Timer? _ocultar; // quita el mensaje de resultado al rato
  String? _ultimoRuta; // copia guardada del último documento
  String? _ultimoNombre;
  bool _buscando = false;
  bool _ocupado = false; // comprobando o imprimiendo: no mezclar conexiones
  DateTime _ultimaComprobacion = DateTime(2000);

  Trabajo _trabajo = Trabajo.nada;
  String _mensaje = '';

  ImpresoraRJ? get _actual {
    for (final i in _impresoras) {
      if (i.mac == _elegida) return i;
    }
    return null;
  }

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _iniciar();
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _subCompartir?.cancel();
    _ocultar?.cancel();
    super.dispose();
  }

  /// Al volver a la app (por ejemplo, desde el PDF), se actualizan las luces.
  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    final reciente =
        DateTime.now().difference(_ultimaComprobacion).inSeconds < 20;
    if (state == AppLifecycleState.resumed && !_ocupado && !reciente) {
      _actualizar();
    }
  }

  Future<void> _iniciar() async {
    final prefs = await SharedPreferences.getInstance();
    _elegida = prefs.getString(_claveElegida);
    final guardadas = prefs.getString(_claveOpciones);
    if (guardadas != null) {
      try {
        _opciones = Opciones.deMapa(
            (jsonDecode(guardadas) as Map).cast<String, Object?>());
      } catch (_) {}
    }
    // Reimprimir solo aparece después de imprimir algo en esta sesión:
    // la copia de una sesión anterior se borra.
    await _borrarUltimo();
    if (mounted) setState(() {});

    _subCompartir = ReceiveSharingIntent.instance.getMediaStream().listen(
      (archivos) {
        final f = _soloArchivos(archivos);
        if (f != null) _imprimirDocumento(f);
      },
      onError: (_) {},
    );

    // "Abrir con… CabPrint" desde otra app.
    _canalAbrir.setMethodCallHandler((c) async {
      if (c.method == 'abrir' && c.arguments is String) {
        _imprimirDocumento(c.arguments as String);
      }
    });

    await _actualizar();

    final iniciales = await ReceiveSharingIntent.instance.getInitialMedia();
    final f = _soloArchivos(iniciales);
    ReceiveSharingIntent.instance.reset();
    if (f != null) {
      await _imprimirDocumento(f);
    } else {
      try {
        final ruta = await _canalAbrir.invokeMethod<String>('inicial');
        if (ruta != null) await _imprimirDocumento(ruta);
      } catch (_) {}
    }
  }

  static const _canalAbrir = MethodChannel('cabprint/abrir');

  /// Solo archivos (PDF o imagen), no enlaces ni texto.
  String? _soloArchivos(List<SharedMediaFile> l) {
    for (final a in l) {
      if (a.type == SharedMediaType.file || a.type == SharedMediaType.image) {
        if (!a.path.startsWith('content:')) return a.path;
      }
    }
    return null;
  }

  Future<bool> _permisos() async {
    final r = await [Permission.bluetoothConnect, Permission.bluetoothScan]
        .request();
    if (r.values.any((s) => s.isDenied || s.isPermanentlyDenied)) {
      _avisar(Trabajo.error,
          'Falta el permiso "Dispositivos cercanos". Actívalo en Ajustes → Aplicaciones → CabPrint → Permisos.');
      return false;
    }
    return true;
  }

  /// Busca las impresoras emparejadas y comprueba la luz de cada una.
  Future<void> _actualizar() async {
    if (_ocupado || !await _permisos()) return;
    _ultimaComprobacion = DateTime.now();
    setState(() {
      _buscando = true;
      _ocupado = true;
    });
    try {
      final lista = await _servicio.buscarEmparejadas();
      if (lista.isNotEmpty && !lista.any((i) => i.mac == _elegida)) {
        await _elegir(lista.first);
      }
      // La elegida arriba. Solo se comprueba esa: con muchas vinculadas,
      // comprobarlas todas tarda demasiado. Las demás se comprueban al tocarlas.
      lista.sort((a, b) => (b.mac == _elegida ? 1 : 0) - (a.mac == _elegida ? 1 : 0));
      for (final imp in lista) {
        if (imp.mac != _elegida) {
          imp
            ..luz = Luz.sinComprobar
            ..detalle = 'Toca para usar esta';
        }
      }
      setState(() => _impresoras = lista);
      final actual = _actual;
      if (actual != null) {
        await _servicio.comprobar(actual);
        if (mounted) setState(() {});
      }
    } catch (_) {
      _avisar(Trabajo.error,
          'No se pudieron buscar las impresoras. Comprueba que el Bluetooth del móvil está activado y pulsa recargar.');
    } finally {
      if (mounted) {
        setState(() {
          _buscando = false;
          _ocupado = false;
        });
      }
    }
  }

  Future<void> _elegirYComprobar(ImpresoraRJ imp) async {
    final anterior = _actual;
    await _elegir(imp);
    if (anterior != null && anterior != imp) {
      anterior
        ..luz = Luz.sinComprobar
        ..detalle = 'Toca para usar esta';
    }
    setState(() => _ocupado = true);
    try {
      await _servicio.comprobar(imp);
    } finally {
      if (mounted) setState(() => _ocupado = false);
    }
  }

  Future<void> _elegir(ImpresoraRJ imp) async {
    setState(() => _elegida = imp.mac);
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(_claveElegida, imp.mac);
  }

  Future<void> _guardarOpciones() async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(_claveOpciones, jsonEncode(_opciones.aMapa()));
  }

  void _cambiarCopias(int n) {
    _olvidarUltimo();
    setState(() => _opciones.copias = n);
    _guardarOpciones();
  }

  Future<void> _abrirAjustes() async {
    _olvidarUltimo();
    await showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      backgroundColor: fondo,
      shape: const RoundedRectangleBorder(),
      builder: (_) => HojaAjustes(opciones: _opciones),
    );
    setState(() {});
    _guardarOpciones();
  }

  // --- Último documento (para reimprimir) ---

  Future<Directory> _carpetaUltimo() async {
    final d = Directory('${(await getApplicationSupportDirectory()).path}/ultimo');
    if (!await d.exists()) await d.create(recursive: true);
    return d;
  }

  /// Quita el botón Reimprimir (y su copia) cuando el usuario hace otra cosa,
  /// para que no dude entre reimprimir o imprimir algo nuevo.
  void _olvidarUltimo() {
    if (_ultimoRuta == null) return;
    setState(() {
      _ultimoRuta = null;
      _ultimoNombre = null;
    });
    _borrarUltimo();
  }

  Future<void> _borrarUltimo() async {
    try {
      final d = await _carpetaUltimo();
      for (final f in d.listSync()) {
        await f.delete();
      }
    } catch (_) {}
  }

  /// Guarda una copia del documento; sustituye a la anterior.
  Future<String> _guardarUltimo(String ruta) async {
    final d = await _carpetaUltimo();
    for (final f in d.listSync()) {
      await f.delete();
    }
    final nombre = ruta.split(Platform.pathSeparator).last;
    final punto = nombre.lastIndexOf('.');
    final ext = punto >= 0 ? nombre.substring(punto) : '.pdf';
    final copia = await File(ruta).copy('${d.path}/ultimo$ext');
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(_claveUltimoNombre, nombre);
    setState(() {
      _ultimoRuta = copia.path;
      _ultimoNombre = nombre;
    });
    return copia.path;
  }

  // --- Imprimir ---

  Future<void> _elegirArchivo() async {
    String? ruta;
    try {
      final res = await FilePicker.platform.pickFiles(
        type: FileType.custom,
        allowedExtensions: ['pdf', 'jpg', 'jpeg', 'png'],
      );
      ruta = res?.files.single.path;
    } catch (_) {
      _avisar(Trabajo.error,
          'No se pudo abrir el documento. Prueba a abrirlo desde su app y pulsa Compartir → CabPrint.');
      return;
    }
    if (ruta != null) await _imprimirDocumento(ruta);
  }

  Future<void> _imprimirDocumento(String ruta) async {
    String copia = ruta;
    try {
      copia = await _guardarUltimo(ruta);
    } catch (_) {
      // Si no se puede guardar la copia, se imprime igual.
    }
    await _imprimir(copia, _opciones);
    // El rango de páginas vale solo para esta impresión.
    setState(() => _opciones
      ..desde = null
      ..hasta = null);
  }

  Future<void> _reimprimir() async {
    final ruta = _ultimoRuta;
    if (ruta != null) {
      await _imprimir(ruta, Opciones.deMapa(_opciones.aMapa())..copias = 1);
    }
  }

  Future<void> _imprimirPrueba() async {
    _olvidarUltimo();
    final imp = _actual;
    if (imp == null) {
      _avisar(Trabajo.error, 'Primero empareja y elige una impresora.');
      return;
    }
    String ruta;
    try {
      ruta = await crearTicketPrueba(imp.nombre);
    } catch (_) {
      _avisar(Trabajo.error, 'No se pudo preparar el ticket de prueba. Vuelve a intentarlo.');
      return;
    }
    await _imprimir(ruta, Opciones(), esPrueba: true);
  }

  Future<void> _imprimir(String ruta, Opciones o, {bool esPrueba = false}) async {
    // Si llega un PDF mientras se comprueban las luces, se espera.
    while (_ocupado) {
      await Future.delayed(const Duration(milliseconds: 300));
    }
    final imp = _actual;
    if (imp == null) {
      _avisar(Trabajo.error,
          'No hay ninguna impresora elegida. Empareja una en Ajustes → Bluetooth y pulsa ⟳.');
      return;
    }

    setState(() => _ocupado = true);
    _avisar(Trabajo.imprimiendo, 'Conectando con ${imp.nombre}…');
    try {
      final error = await _servicio.imprimir(
        imp,
        ruta,
        o,
        (texto) => _avisar(Trabajo.imprimiendo, texto),
      );
      if (error == null) {
        _avisar(
          Trabajo.ok,
          esPrueba
              ? 'Prueba enviada. ¿La barra sale negra de lado a lado?'
              : 'Impreso correctamente.',
        );
      } else {
        _avisar(Trabajo.error, error);
      }
    } catch (_) {
      imp
        ..luz = Luz.roja
        ..detalle = 'Sin conexión';
      _avisar(Trabajo.error,
          'No se pudo conectar con la impresora. Comprueba que está encendida y que ningún otro móvil está conectado a ella.');
    } finally {
      if (mounted) setState(() => _ocupado = false);
    }
  }

  /// Muestra el resultado. El de "impreso" y los errores se quitan solos.
  void _avisar(Trabajo t, String m) {
    if (!mounted) return;
    _ocultar?.cancel();
    setState(() {
      _trabajo = t;
      _mensaje = m;
    });
    if (t == Trabajo.ok || t == Trabajo.error) {
      _ocultar = Timer(Duration(seconds: t == Trabajo.ok ? 4 : 10), () {
        if (mounted) setState(() => _trabajo = Trabajo.nada);
      });
    }
  }

  Future<void> _abrirVincular() async {
    _olvidarUltimo();
    final vinculada = await Navigator.push<bool>(
      context,
      MaterialPageRoute(builder: (_) => const PantallaVincular()),
    );
    if (vinculada == true) {
      _ultimaComprobacion = DateTime(2000);
      await _actualizar();
    }
  }

  void _abrir(Widget pagina) {
    Navigator.pop(context); // cierra el menú
    Navigator.push(context, MaterialPageRoute(builder: (_) => pagina));
  }

  // --- Pantalla ---

  @override
  Widget build(BuildContext context) {
    final libre = !_ocupado && _actual != null;
    return Scaffold(
      appBar: AppBar(
        toolbarHeight: 78,
        title: const LogoBloques(escala: 0.42),
        actions: [
          IconButton(
            icon: const Icon(Icons.refresh, size: 28),
            tooltip: 'Comprobar impresoras',
            onPressed: _ocupado
                ? null
                : () {
                    _olvidarUltimo();
                    _actualizar();
                  },
          ),
          const SizedBox(width: 8),
        ],
      ),
      drawer: _menu(),
      body: SafeArea(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Expanded(
              child: ListView(
                padding: const EdgeInsets.fromLTRB(16, 8, 22, 16),
                children: [
                  Text('IMPRESORA', style: estiloTitular(14)),
                  const SizedBox(height: 10),
                  if (_impresoras.isEmpty)
                    Bloque(
                      sombra: 4,
                      padding: const EdgeInsets.all(14),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [
                          Row(
                            children: [
                              const Icon(Icons.bluetooth_disabled, size: 26),
                              const SizedBox(width: 12),
                              Expanded(
                                child: Text(
                                  _buscando
                                      ? 'Buscando impresoras…'
                                      : 'Aún no hay ninguna impresora vinculada.',
                                  style: const TextStyle(
                                      fontSize: 16, fontWeight: FontWeight.w700),
                                ),
                              ),
                            ],
                          ),
                          if (!_buscando) ...[
                            const SizedBox(height: 14),
                            Boton(
                              texto: 'VINCULAR IMPRESORA',
                              icono: Icons.bluetooth_searching,
                              onTap: _ocupado ? null : _abrirVincular,
                            ),
                          ],
                        ],
                      ),
                    )
                  else
                    // Lista fija: se elige tocando, no se arrastra.
                    for (final imp in _impresoras) ...[
                      _TarjetaImpresora(
                        imp: imp,
                        elegida: imp.mac == _elegida,
                        onTap: _ocupado
                            ? null
                            : () {
                                _olvidarUltimo();
                                _elegirYComprobar(imp);
                              },
                      ),
                      const SizedBox(height: 14),
                    ],
                  const SizedBox(height: 10),
                  Text('NÚMERO DE COPIAS', style: estiloTitular(14)),
                  const SizedBox(height: 10),
                  Row(
                    children: [
                      for (final n in [1, 2]) ...[
                        Opcion(
                          texto: '$n',
                          activa: _opciones.copias == n,
                          onTap: _ocupado ? null : () => _cambiarCopias(n),
                        ),
                        const SizedBox(width: 12),
                      ],
                      Opcion(
                        texto: _opciones.copias > 2 ? '${_opciones.copias}' : '+',
                        activa: _opciones.copias > 2,
                        etiqueta: 'Más opciones de impresión',
                        onTap: _ocupado ? null : _abrirAjustes,
                      ),
                    ],
                  ),
                  if (_opciones.resumen().isNotEmpty) ...[
                    const SizedBox(height: 10),
                    Text(_opciones.resumen(),
                        style: const TextStyle(
                            fontSize: 14, fontWeight: FontWeight.w700)),
                  ],
                  if (_trabajo != Trabajo.nada) ...[
                    const SizedBox(height: 22),
                    _Resultado(trabajo: _trabajo, mensaje: _mensaje),
                  ],
                ],
              ),
            ),
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 8, 22, 18),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Boton(
                    texto: 'ELEGIR PDF E IMPRIMIR',
                    icono: Icons.print,
                    principal: true,
                    onTap: libre ? _elegirArchivo : null,
                  ),
                  if (_ultimoRuta != null) ...[
                    const SizedBox(height: 14),
                    Boton(
                      texto: 'REIMPRIMIR: ${_ultimoNombre ?? 'último'}',
                      icono: Icons.replay,
                      onTap: libre ? _reimprimir : null,
                    ),
                  ],
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _menu() {
    Widget opcion(IconData icono, String texto, VoidCallback onTap) => ListTile(
          minTileHeight: 56,
          leading: Icon(icono, color: tinta, size: 26),
          title: Text(texto,
              style: const TextStyle(fontSize: 18, fontWeight: FontWeight.w700)),
          onTap: onTap,
        );
    return Drawer(
      child: SafeArea(
        child: ListView(
          children: [
            const Padding(
              padding: EdgeInsets.fromLTRB(24, 24, 24, 28),
              child: Align(
                alignment: Alignment.centerLeft,
                child: LogoBloques(escala: 1),
              ),
            ),
            Container(height: 3, color: tinta),
            opcion(Icons.bluetooth_searching, 'Vincular una impresora', () {
              Navigator.pop(context);
              if (!_ocupado) _abrirVincular();
            }),
            opcion(Icons.receipt_long, 'Imprimir ticket de prueba', () {
              Navigator.pop(context);
              if (!_ocupado) _imprimirPrueba();
            }),
            opcion(Icons.menu_book, 'Instrucciones',
                () => _abrir(paginaInstrucciones)),
            opcion(Icons.lock_outline, 'Privacidad y código libre',
                () => _abrir(paginaPrivacidad)),
            opcion(Icons.info_outline, 'Acerca de', () => _abrir(paginaAcerca)),
          ],
        ),
      ),
    );
  }
}

class _TarjetaImpresora extends StatelessWidget {
  const _TarjetaImpresora({
    required this.imp,
    required this.elegida,
    required this.onTap,
  });

  final ImpresoraRJ imp;
  final bool elegida;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final bateria = imp.bateria;
    final estado =
        bateria == null ? imp.detalle : '${imp.detalle} · Batería $bateria %';
    return Bloque(
      onTap: onTap,
      sombra: 4,
      etiqueta: '${imp.nombre}, $estado${elegida ? ', elegida' : ''}',
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
      child: Row(
        children: [
          _Semaforo(luz: imp.luz),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(imp.nombre, style: estiloTitular(15)),
                const SizedBox(height: 2),
                Text(estado, style: const TextStyle(fontSize: 14)),
              ],
            ),
          ),
          const SizedBox(width: 8),
          Container(
            width: 26,
            height: 26,
            decoration: BoxDecoration(
              color: elegida ? tinta : blanco,
              border: Border.all(color: tinta, width: 2.5),
            ),
            child: elegida
                ? const Icon(Icons.check, color: blanco, size: 18)
                : null,
          ),
        ],
      ),
    );
  }
}

/// Luz de estado: verde, ámbar, roja o gris (comprobando).
class _Semaforo extends StatelessWidget {
  const _Semaforo({required this.luz});

  final Luz luz;

  @override
  Widget build(BuildContext context) {
    if (luz == Luz.comprobando) {
      return const SizedBox(
        width: 20,
        height: 20,
        child: CircularProgressIndicator(strokeWidth: 3),
      );
    }
    final color = switch (luz) {
      Luz.verde => verde,
      Luz.amarilla => ambar,
      Luz.sinComprobar => fondo,
      _ => rojo,
    };
    return Container(
      width: 20,
      height: 20,
      decoration: BoxDecoration(
        color: color,
        shape: BoxShape.circle,
        border: Border.all(color: tinta, width: 2.5),
      ),
    );
  }
}

class _Resultado extends StatelessWidget {
  const _Resultado({required this.trabajo, required this.mensaje});

  final Trabajo trabajo;
  final String mensaje;

  @override
  Widget build(BuildContext context) {
    final Widget icono = switch (trabajo) {
      Trabajo.ok => const Icon(Icons.check_circle, size: 30, color: verde),
      Trabajo.error => const Icon(Icons.error, size: 30, color: rojo),
      _ => const SizedBox(
          width: 26, height: 26, child: CircularProgressIndicator(strokeWidth: 4)),
    };
    return Bloque(
      sombra: 4,
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
      child: Row(
        children: [
          icono,
          const SizedBox(width: 12),
          Expanded(
            child: Text(
              mensaje,
              style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w700),
            ),
          ),
        ],
      ),
    );
  }
}
