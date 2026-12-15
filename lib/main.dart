import 'dart:async';

import 'package:another_brother/printer_info.dart' show ErrorCode;
import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import 'package:permission_handler/permission_handler.dart';
import 'package:receive_sharing_intent/receive_sharing_intent.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'impresoras.dart';
import 'paginas.dart';

void main() => runApp(const ImpresionApp());

class ImpresionApp extends StatelessWidget {
  const ImpresionApp({super.key});

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      title: 'Imprimir CTC',
      debugShowCheckedModeBanner: false,
      theme: ThemeData(
        colorSchemeSeed: const Color(0xFF1B7F3B),
        useMaterial3: true,
      ),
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

class _PantallaPrincipalState extends State<PantallaPrincipal> {
  static const _claveElegida = 'impresora_elegida';

  final _servicio = ServicioImpresoras();
  StreamSubscription<List<SharedMediaFile>>? _subCompartir;

  List<ImpresoraRJ> _impresoras = [];
  String? _elegida; // MAC de la impresora seleccionada
  bool _buscando = false;
  bool _ocupado = false; // comprobando o imprimiendo: no mezclar conexiones

  Trabajo _trabajo = Trabajo.nada;
  String _mensaje = 'Comparte un PDF con "Imprimir CTC" o pulsa el botón.';

  ImpresoraRJ? get _actual {
    for (final i in _impresoras) {
      if (i.mac == _elegida) return i;
    }
    return null;
  }

  @override
  void initState() {
    super.initState();
    _iniciar();
  }

  @override
  void dispose() {
    _subCompartir?.cancel();
    super.dispose();
  }

  Future<void> _iniciar() async {
    final prefs = await SharedPreferences.getInstance();
    _elegida = prefs.getString(_claveElegida);

    _subCompartir = ReceiveSharingIntent.instance.getMediaStream().listen(
      (archivos) {
        if (archivos.isNotEmpty) _imprimir(archivos.first.path);
      },
      onError: (_) {},
    );

    await _actualizar();

    final iniciales = await ReceiveSharingIntent.instance.getInitialMedia();
    if (iniciales.isNotEmpty) {
      await _imprimir(iniciales.first.path);
      ReceiveSharingIntent.instance.reset();
    }
  }

  Future<bool> _permisos() async {
    final r = await [Permission.bluetoothConnect, Permission.bluetoothScan]
        .request();
    if (r.values.any((s) => s.isDenied || s.isPermanentlyDenied)) {
      _avisar(Trabajo.error,
          'Falta el permiso "Dispositivos cercanos". Actívalo en Ajustes → Aplicaciones → Imprimir CTC → Permisos.');
      return false;
    }
    return true;
  }

  /// Busca las impresoras emparejadas y comprueba la luz de cada una.
  Future<void> _actualizar() async {
    if (_ocupado || !await _permisos()) return;
    setState(() {
      _buscando = true;
      _ocupado = true;
    });
    try {
      final lista = await _servicio.buscarEmparejadas();
      setState(() => _impresoras = lista);
      // Si solo hay una, o la elegida ya no está, se elige la primera.
      if (lista.isNotEmpty && _actual == null) await _elegir(lista.first);
      for (final imp in lista) {
        setState(() {}); // muestra "Comprobando…"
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

  Future<void> _elegirArchivo() async {
    final res = await FilePicker.platform.pickFiles(
      type: FileType.custom,
      allowedExtensions: ['pdf', 'jpg', 'jpeg', 'png'],
    );
    final ruta = res?.files.single.path;
    if (ruta != null) await _imprimir(ruta);
  }

  Future<void> _imprimir(String ruta) async {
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
        (texto) => _avisar(Trabajo.imprimiendo, texto),
      );
      _servicio.aplicar(imp, codigo);
      if (codigo == ErrorCode.ERROR_NONE) {
        _avisar(Trabajo.ok, 'Impreso correctamente.');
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

  void _avisar(Trabajo t, String m) {
    if (!mounted) return;
    setState(() {
      _trabajo = t;
      _mensaje = m;
    });
  }

  void _abrir(Widget pagina) {
    Navigator.pop(context); // cierra el menú
    Navigator.push(context, MaterialPageRoute(builder: (_) => pagina));
  }

  @override
  Widget build(BuildContext context) {
    final t = Theme.of(context).textTheme;
    return Scaffold(
      appBar: AppBar(
        title: const Text('Imprimir CTC'),
        actions: [
          IconButton(
            icon: const Icon(Icons.refresh),
            tooltip: 'Comprobar impresoras',
            onPressed: _ocupado ? null : _actualizar,
          ),
        ],
      ),
      drawer: Drawer(
        child: ListView(
          children: [
            const DrawerHeader(
              child: Align(
                alignment: Alignment.bottomLeft,
                child: Text('Imprimir CTC', style: TextStyle(fontSize: 24)),
              ),
            ),
            ListTile(
              leading: const Icon(Icons.menu_book),
              title: const Text('Instrucciones'),
              onTap: () => _abrir(paginaInstrucciones),
            ),
            ListTile(
              leading: const Icon(Icons.lock),
              title: const Text('Privacidad y código libre'),
              onTap: () => _abrir(paginaPrivacidad),
            ),
            ListTile(
              leading: const Icon(Icons.info_outline),
              title: const Text('Acerca de'),
              onTap: () => _abrir(paginaAcerca),
            ),
          ],
        ),
      ),
      body: SafeArea(
        child: Padding(
          padding: const EdgeInsets.all(16),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Expanded(
                child: ListView(
                  children: [
                    Text('Impresoras', style: t.titleMedium),
                    const SizedBox(height: 8),
                    if (_impresoras.isEmpty)
                      Card(
                        child: ListTile(
                          leading: const Icon(Icons.bluetooth_disabled),
                          title: Text(_buscando
                              ? 'Buscando impresoras…'
                              : 'No hay impresoras emparejadas'),
                          subtitle: _buscando
                              ? null
                              : const Text(
                                  'Emparéjala en Ajustes → Bluetooth y pulsa ⟳.'),
                        ),
                      )
                    else
                      // Lista fija: se elige tocando, no se arrastra.
                      for (final imp in _impresoras)
                        _TarjetaImpresora(
                          imp: imp,
                          elegida: imp.mac == _elegida,
                          onTap: _ocupado ? null : () => _elegir(imp),
                        ),
                    const SizedBox(height: 48),
                    _Resultado(trabajo: _trabajo, mensaje: _mensaje),
                  ],
                ),
              ),
              const SizedBox(height: 12),
              FilledButton.icon(
                onPressed: _ocupado || _actual == null ? null : _elegirArchivo,
                icon: const Icon(Icons.picture_as_pdf),
                label: const Padding(
                  padding: EdgeInsets.symmetric(vertical: 16),
                  child: Text('Elegir PDF e imprimir',
                      style: TextStyle(fontSize: 18)),
                ),
              ),
            ],
          ),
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
    final esquema = Theme.of(context).colorScheme;
    return Card(
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(12),
        side: BorderSide(
          color: elegida ? esquema.primary : Colors.transparent,
          width: 2,
        ),
      ),
      child: ListTile(
        onTap: onTap,
        leading: _Semaforo(luz: imp.luz),
        title: Text(imp.nombre),
        subtitle: Text(imp.detalle),
        trailing: Icon(
          elegida ? Icons.check_circle : Icons.radio_button_unchecked,
          color: elegida ? esquema.primary : Colors.grey,
        ),
      ),
    );
  }
}

/// Luz de estado: verde, amarilla, roja o gris (comprobando).
class _Semaforo extends StatelessWidget {
  const _Semaforo({required this.luz});

  final Luz luz;

  @override
  Widget build(BuildContext context) {
    final color = switch (luz) {
      Luz.verde => Colors.green,
      Luz.amarilla => Colors.amber,
      Luz.roja => Colors.red,
      Luz.comprobando => Colors.grey,
    };
    final punto = Container(
      width: 18,
      height: 18,
      decoration: BoxDecoration(
        color: color,
        shape: BoxShape.circle,
        boxShadow: [
          if (luz != Luz.comprobando)
            BoxShadow(color: color.withValues(alpha: 0.6), blurRadius: 8),
        ],
      ),
    );
    return SizedBox(
      width: 28,
      height: 28,
      child: Center(
        child: luz == Luz.comprobando
            ? const SizedBox(
                width: 18,
                height: 18,
                child: CircularProgressIndicator(strokeWidth: 2),
              )
            : punto,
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
    final esquema = Theme.of(context).colorScheme;
    final Widget icono = switch (trabajo) {
      Trabajo.imprimiendo => const SizedBox(
          width: 64, height: 64, child: CircularProgressIndicator()),
      Trabajo.ok => const Icon(Icons.check_circle, size: 80, color: Colors.green),
      Trabajo.error => const Icon(Icons.error, size: 80, color: Colors.red),
      Trabajo.nada => Icon(Icons.print, size: 80, color: esquema.primary),
    };
    return Column(
      children: [
        icono,
        const SizedBox(height: 16),
        Text(
          mensaje,
          textAlign: TextAlign.center,
          style: Theme.of(context).textTheme.titleMedium,
        ),
      ],
    );
  }
}
