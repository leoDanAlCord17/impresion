import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:another_brother/printer_info.dart' show ErrorCode;
import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import 'package:path_provider/path_provider.dart';
import 'package:permission_handler/permission_handler.dart';
import 'package:receive_sharing_intent/receive_sharing_intent.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'ajustes.dart';
import 'estilo.dart';
import 'impresoras.dart';
import 'paginas.dart';
import 'prueba.dart';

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
    _ultimoNombre = prefs.getString(_claveUltimoNombre);
    _ultimoRuta = await _buscarUltimo();
    if (mounted) setState(() {});

    _subCompartir = ReceiveSharingIntent.instance.getMediaStream().listen(
      (archivos) {
        if (archivos.isNotEmpty) _imprimirDocumento(archivos.first.path);
      },
      onError: (_) {},
    );

    await _actualizar();

    final iniciales = await ReceiveSharingIntent.instance.getInitialMedia();
    if (iniciales.isNotEmpty) {
      await _imprimirDocumento(iniciales.first.path);
      ReceiveSharingIntent.instance.reset();
    }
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
      setState(() => _impresoras = lista);
      if (lista.isNotEmpty && _actual == null) await _elegir(lista.first);
      for (final imp in lista) {
        await _servicio.comprobar(imp);
        if (mounted) setState(() {});
      }
    } catch (e) {
      _avisar(Trabajo.error, 'No se pudo buscar impresoras: $e');
    } finally {
      if (mounted) {
        setState(() {
          _buscando = false;
          _ocupado = false;
        });
      }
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
    setState(() => _opciones.copias = n);
    _guardarOpciones();
  }

  Future<void> _abrirAjustes() async {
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

  Future<String?> _buscarUltimo() async {
    final d = await _carpetaUltimo();
    final archivos = d.listSync().whereType<File>().toList();
    return archivos.isEmpty ? null : archivos.first.path;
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
    final res = await FilePicker.platform.pickFiles(
      type: FileType.custom,
      allowedExtensions: ['pdf', 'jpg', 'jpeg', 'png'],
    );
    final ruta = res?.files.single.path;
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
    final imp = _actual;
    if (imp == null) {
      _avisar(Trabajo.error, 'Primero empareja y elige una impresora.');
      return;
    }
    final ruta = await crearTicketPrueba(imp.nombre);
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
      final codigo = await _servicio.imprimir(
        imp,
        ruta,
        o,
        (texto) => _avisar(Trabajo.imprimiendo, texto),
      );
      _servicio.aplicar(imp, codigo);
      if (codigo == ErrorCode.ERROR_NONE) {
        _avisar(
          Trabajo.ok,
          esPrueba
              ? 'Prueba enviada. ¿La barra sale negra de lado a lado?'
              : 'Impreso correctamente.',
        );
      } else {
        _avisar(Trabajo.error, imp.detalle);
      }
    } catch (e) {
      imp
        ..luz = Luz.roja
        ..detalle = 'Sin conexión';
      _avisar(Trabajo.error, 'Error al imprimir: $e');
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
        title: const LogoLinea(alto: 32),
        actions: [
          IconButton(
            icon: const Icon(Icons.refresh, size: 28),
            tooltip: 'Comprobar impresoras',
            onPressed: _ocupado ? null : _actualizar,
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
                      child: Row(
                        children: [
                          const Icon(Icons.bluetooth_disabled, size: 28),
                          const SizedBox(width: 14),
                          Expanded(
                            child: Text(
                              _buscando
                                  ? 'Buscando impresoras…'
                                  : 'No hay impresoras emparejadas. Emparéjala en Ajustes → Bluetooth y pulsa ⟳.',
                              style: const TextStyle(fontSize: 16),
                            ),
                          ),
                        ],
                      ),
                    )
                  else
                    // Lista fija: se elige tocando, no se arrastra.
                    for (final imp in _impresoras) ...[
                      _TarjetaImpresora(
                        imp: imp,
                        elegida: imp.mac == _elegida,
                        onTap: _ocupado ? null : () => _elegir(imp),
                      ),
                      const SizedBox(height: 14),
                    ],
                  const SizedBox(height: 10),
                  Row(
                    children: [
                      Text('COPIAS', style: estiloTitular(14)),
                      const SizedBox(width: 16),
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
                  const SizedBox(height: 14),
                  Boton(
                    texto: _ultimoNombre == null || _ultimoRuta == null
                        ? 'REIMPRIMIR EL ÚLTIMO'
                        : 'REIMPRIMIR: $_ultimoNombre',
                    icono: Icons.replay,
                    onTap: libre && _ultimoRuta != null ? _reimprimir : null,
                  ),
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
