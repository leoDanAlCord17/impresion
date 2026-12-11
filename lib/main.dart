import 'dart:async';

import 'package:another_brother/custom_paper.dart';
import 'package:another_brother/printer_info.dart';
import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import 'package:permission_handler/permission_handler.dart';
import 'package:receive_sharing_intent/receive_sharing_intent.dart';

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
      home: const PantallaImpresion(),
    );
  }
}

/// Estado que se muestra al conductor.
enum Estado { listo, trabajando, ok, error }

class PantallaImpresion extends StatefulWidget {
  const PantallaImpresion({super.key});

  @override
  State<PantallaImpresion> createState() => _PantallaImpresionState();
}

class _PantallaImpresionState extends State<PantallaImpresion> {
  /// Nombres Bluetooth que buscamos entre los dispositivos emparejados.
  /// Brother los nombra "RJ-4030_1234", "RJ-4230B_5893", etc.
  static const _modelosBuscados = ['RJ-4030', 'RJ-4230B'];

  StreamSubscription<List<SharedMediaFile>>? _subCompartir;

  Estado _estado = Estado.listo;
  String _mensaje = 'Comparte un PDF con esta app para imprimirlo.';
  String? _impresora;

  @override
  void initState() {
    super.initState();
    _iniciar();
  }

  Future<void> _iniciar() async {
    await _pedirPermisos();
    await _detectarImpresora(silencioso: true);

    // PDF compartido con la app ya abierta.
    _subCompartir = ReceiveSharingIntent.instance.getMediaStream().listen(
      (archivos) {
        if (archivos.isNotEmpty) _imprimir(archivos.first.path);
      },
      onError: (_) {},
    );

    // PDF compartido que abrió la app.
    final iniciales = await ReceiveSharingIntent.instance.getInitialMedia();
    if (iniciales.isNotEmpty) {
      await _imprimir(iniciales.first.path);
      ReceiveSharingIntent.instance.reset();
    }
  }

  @override
  void dispose() {
    _subCompartir?.cancel();
    super.dispose();
  }

  Future<bool> _pedirPermisos() async {
    final resultados = await [
      Permission.bluetoothConnect,
      Permission.bluetoothScan,
    ].request();
    final denegado = resultados.values.any((s) => s.isPermanentlyDenied);
    if (denegado) {
      _poner(Estado.error,
          'Falta el permiso de "Dispositivos cercanos". Actívalo en Ajustes → Aplicaciones → Imprimir CTC → Permisos.');
      return false;
    }
    return true;
  }

  /// Busca entre los dispositivos Bluetooth emparejados una RJ compatible.
  Future<BluetoothPrinter?> _detectarImpresora({bool silencioso = false}) async {
    try {
      final printer = Printer();
      final info = PrinterInfo()
        ..printerModel = Model.RJ_4030
        ..port = Port.BLUETOOTH;
      await printer.setPrinterInfo(info);
      final encontradas = await printer.getBluetoothPrinters(_modelosBuscados);
      if (encontradas.isEmpty) {
        setState(() => _impresora = null);
        if (!silencioso) {
          _poner(Estado.error,
              'No hay ninguna impresora RJ-4030 o RJ-4230B emparejada. Emparéjala en Ajustes → Bluetooth y vuelve a intentarlo.');
        }
        return null;
      }
      final elegida = encontradas.first;
      setState(() => _impresora = elegida.modelName);
      return elegida;
    } catch (e) {
      if (!silencioso) _poner(Estado.error, 'Error buscando la impresora: $e');
      return null;
    }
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
    if (_estado == Estado.trabajando) return;
    _poner(Estado.trabajando, 'Buscando impresora…');

    if (!await _pedirPermisos()) return;
    final bt = await _detectarImpresora();
    if (bt == null) return;

    final es4230 = bt.modelName.contains('4230');
    final printer = Printer();
    final info = PrinterInfo()
      ..printerModel = es4230 ? Model.RJ_4230B : Model.RJ_4030
      ..port = Port.BLUETOOTH
      ..macAddress = bt.macAddress
      ..printMode = PrintMode.FIT_TO_PAGE
      ..isAutoCut = false
      ..numberOfCopies = 1
      // Densidad máxima (rango -5 a +5) mientras probamos impresiones claras.
      ..rjDensity = 5
      // Rollo continuo de 102 mm (4").
      ..binCustomPaper =
          es4230 ? BinPaper_RJ4230.RD_W4in : BinPaper_RJ4030.RD_W4in;

    try {
      await printer.setPrinterInfo(info);
      PrinterStatus estado;

      if (ruta.toLowerCase().endsWith('.pdf')) {
        final paginas = await printer.getPdfFilePages(ruta);
        if (paginas <= 0) {
          _poner(Estado.error, 'No se pudo leer el PDF.');
          return;
        }
        estado = PrinterStatus();
        for (var p = 1; p <= paginas; p++) {
          _poner(Estado.trabajando, 'Imprimiendo página $p de $paginas…');
          estado = await printer.printPdfFile(ruta, p);
          if (estado.errorCode != ErrorCode.ERROR_NONE) break;
        }
      } else {
        _poner(Estado.trabajando, 'Imprimiendo…');
        estado = await printer.printFile(ruta);
      }

      if (estado.errorCode == ErrorCode.ERROR_NONE) {
        _poner(Estado.ok, 'Impreso correctamente.');
      } else {
        _poner(Estado.error, _traducirError(estado.errorCode));
      }
    } catch (e) {
      _poner(Estado.error, 'Error al imprimir: $e');
    }
  }

  String _traducirError(ErrorCode codigo) {
    if (codigo == ErrorCode.ERROR_COMMUNICATION_ERROR ||
        codigo == ErrorCode.ERROR_BROTHER_PRINTER_NOT_FOUND) {
      return 'No se puede conectar con la impresora. Comprueba que está encendida, con el Bluetooth activo y que ningún otro móvil está conectado a ella.';
    }
    if (codigo == ErrorCode.ERROR_PAPER_EMPTY) return 'La impresora no tiene papel.';
    if (codigo == ErrorCode.ERROR_COVER_OPEN) return 'La tapa de la impresora está abierta.';
    if (codigo == ErrorCode.ERROR_BATTERY_EMPTY) return 'La batería de la impresora está agotada.';
    if (codigo == ErrorCode.ERROR_PAPER_JAM) return 'Papel atascado.';
    if (codigo == ErrorCode.ERROR_OVERHEAT) return 'La impresora está demasiado caliente. Espera un poco.';
    if (codigo == ErrorCode.ERROR_WRONG_LABEL) return 'El papel no es el correcto (debe ser rollo de 102 mm).';
    return 'Error de impresión: ${codigo.getName()}';
  }

  void _poner(Estado e, String m) {
    if (!mounted) return;
    setState(() {
      _estado = e;
      _mensaje = m;
    });
  }

  @override
  Widget build(BuildContext context) {
    final esquema = Theme.of(context).colorScheme;
    final (icono, color) = switch (_estado) {
      Estado.listo => (Icons.print, esquema.primary),
      Estado.trabajando => (Icons.hourglass_top, esquema.primary),
      Estado.ok => (Icons.check_circle, Colors.green),
      Estado.error => (Icons.error, Colors.red),
    };

    return Scaffold(
      appBar: AppBar(title: const Text('Imprimir CTC')),
      body: SafeArea(
        child: Padding(
          padding: const EdgeInsets.all(24),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Card(
                child: ListTile(
                  leading: Icon(
                    Icons.bluetooth,
                    color: _impresora == null ? Colors.grey : esquema.primary,
                  ),
                  title: Text(_impresora ?? 'Sin impresora emparejada'),
                  subtitle: const Text('Impresora'),
                  trailing: IconButton(
                    icon: const Icon(Icons.refresh),
                    tooltip: 'Buscar de nuevo',
                    onPressed: _estado == Estado.trabajando
                        ? null
                        : () => _detectarImpresora(),
                  ),
                ),
              ),
              const Spacer(),
              if (_estado == Estado.trabajando)
                const Center(child: CircularProgressIndicator())
              else
                Icon(icono, size: 96, color: color),
              const SizedBox(height: 24),
              Text(
                _mensaje,
                textAlign: TextAlign.center,
                style: Theme.of(context).textTheme.titleMedium,
              ),
              const Spacer(),
              FilledButton.icon(
                onPressed: _estado == Estado.trabajando ? null : _elegirArchivo,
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
