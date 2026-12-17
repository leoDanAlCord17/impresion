import 'dart:async';
import 'dart:io';
import 'dart:typed_data';

import 'package:another_brother/custom_paper.dart';
import 'package:another_brother/printer_info.dart';
import 'package:flutter/foundation.dart';
import 'package:image/image.dart' as img;
import 'package:path_provider/path_provider.dart';
import 'package:pdfx/pdfx.dart' as pdfx;

/// Luz del semáforo de cada impresora.
enum Luz { comprobando, verde, amarilla, roja }

class ImpresoraRJ {
  ImpresoraRJ(this.nombre, this.mac);

  final String nombre;
  final String mac;
  Luz luz = Luz.comprobando;
  String detalle = 'Comprobando…';
  int? bateria; // % aproximado, si la impresora lo informa

  bool get es4230 => nombre.contains('4230');
}

/// Opciones de impresión. Por defecto: lo más simple y lo que mejor se lee.
class Opciones {
  int copias = 1;
  int? desde; // null = todas las páginas
  int? hasta;
  bool horizontal = false;
  bool ajustarAncho = true; // false = tamaño real
  bool recortarMargenes = true;
  int densidad = 5; // -5 (más claro) a +5 (más oscuro)

  /// Lo que se recuerda entre usos (el rango de páginas no: es de cada vez).
  Map<String, Object> aMapa() => {
        'copias': copias,
        'horizontal': horizontal,
        'ajustarAncho': ajustarAncho,
        'recortarMargenes': recortarMargenes,
        'densidad': densidad,
      };

  static Opciones deMapa(Map<String, Object?> m) => Opciones()
    ..copias = (m['copias'] as int?) ?? 1
    ..horizontal = (m['horizontal'] as bool?) ?? false
    ..ajustarAncho = (m['ajustarAncho'] as bool?) ?? true
    ..recortarMargenes = (m['recortarMargenes'] as bool?) ?? true
    ..densidad = (m['densidad'] as int?) ?? 5;

  /// Resumen corto de lo que no está por defecto, para mostrarlo en pantalla.
  String resumen() {
    final partes = <String>[
      if (desde != null || hasta != null)
        'Páginas ${desde ?? 1}–${hasta ?? 'fin'}',
      if (horizontal) 'Horizontal',
      if (!ajustarAncho) 'Tamaño real',
      if (!recortarMargenes) 'Con márgenes',
      if (densidad != 5) 'Densidad ${densidad > 0 ? '+' : ''}$densidad',
    ];
    return partes.join(' · ');
  }
}

/// Habla con las impresoras Brother RJ por Bluetooth (SDK oficial de Brother).
class ServicioImpresoras {
  /// Brother nombra el Bluetooth "RJ-4030_1234", "RJ-4230B_5893", etc.
  static const _modelos = ['RJ-4030', 'RJ-4230B'];

  /// Ancho al que se renderiza cada página del PDF antes de recortarla.
  static const _anchoRender = 1700.0;

  /// Impresoras RJ compatibles emparejadas en Ajustes → Bluetooth.
  Future<List<ImpresoraRJ>> buscarEmparejadas() async {
    final printer = Printer();
    await printer.setPrinterInfo(PrinterInfo()
      ..printerModel = Model.RJ_4030
      ..port = Port.BLUETOOTH);
    final lista = await printer.getBluetoothPrinters(_modelos);
    return [for (final p in lista) ImpresoraRJ(p.modelName, p.macAddress)];
  }

  PrinterInfo _info(ImpresoraRJ imp, [Opciones? o]) => PrinterInfo()
    ..printerModel = imp.es4230 ? Model.RJ_4230B : Model.RJ_4030
    ..port = Port.BLUETOOTH
    ..macAddress = imp.mac
    ..printMode = (o?.ajustarAncho ?? true) ? PrintMode.FIT_TO_PAGE : PrintMode.ORIGINAL
    ..orientation = (o?.horizontal ?? false) ? Orientation.LANDSCAPE : Orientation.PORTRAIT
    ..isAutoCut = false
    ..numberOfCopies = 1
    ..rjDensity = o?.densidad ?? 5
    // Rollo continuo de 102 mm (4").
    ..binCustomPaper =
        imp.es4230 ? BinPaper_RJ4230.RD_W4in : BinPaper_RJ4030.RD_W4in;

  /// Pregunta a la impresora cómo está y actualiza su luz y su batería.
  Future<void> comprobar(ImpresoraRJ imp) async {
    imp
      ..luz = Luz.comprobando
      ..detalle = 'Comprobando…';
    try {
      final printer = Printer();
      await printer.setPrinterInfo(_info(imp));
      var estado = await printer
          .getPrinterStatus()
          .timeout(const Duration(seconds: 20));
      if (_esConexion(estado.errorCode)) {
        // Bluetooth a veces falla al primer intento: uno más.
        await Future.delayed(const Duration(seconds: 2));
        estado = await printer
            .getPrinterStatus()
            .timeout(const Duration(seconds: 20));
      }
      _leerBateria(imp, estado);
      aplicar(imp, estado.errorCode);
      if (imp.luz == Luz.verde && (imp.bateria ?? 100) <= 20) {
        imp
          ..luz = Luz.amarilla
          ..detalle = 'Batería baja';
      }
    } on TimeoutException {
      imp
        ..luz = Luz.roja
        ..detalle = 'No responde';
    } catch (_) {
      imp
        ..luz = Luz.roja
        ..detalle = 'Sin conexión';
    }
  }

  void _leerBateria(ImpresoraRJ imp, PrinterStatus s) {
    final max = s.maxOfBatteryResidualQuantityLevel;
    final actual = s.batteryResidualQuantityLevel;
    imp.bateria = (max > 0 && actual >= 0 && actual <= max)
        ? (actual * 100 / max).round()
        : null;
  }

  /// Imprime un PDF o una imagen según [o], con un reintento si falla la
  /// conexión. Por defecto los PDF se imprimen sin los márgenes blancos.
  Future<ErrorCode> imprimir(
    ImpresoraRJ imp,
    String ruta,
    Opciones o,
    void Function(String) progreso,
  ) async {
    final copias = o.copias;
    final printer = Printer();
    await printer.setPrinterInfo(_info(imp, o));

    // Prepara las páginas: imágenes recortadas, o el PDF tal cual si falla.
    List<String>? imagenes;
    final esPdf = ruta.toLowerCase().endsWith('.pdf');
    if (esPdf) {
      progreso('Preparando documento…');
      try {
        imagenes = o.recortarMargenes
            ? await _paginasRecortadas(ruta, o.desde, o.hasta)
            : null;
      } catch (_) {
        imagenes = null; // se imprime el PDF sin recortar
      }
    } else {
      imagenes = [ruta];
    }

    final lista = imagenes;
    // Páginas a imprimir: las imágenes ya vienen filtradas por el rango.
    var primera = 1;
    int ultima;
    if (lista != null) {
      ultima = lista.length;
    } else {
      final total = await printer.getPdfFilePages(ruta);
      primera = (o.desde ?? 1).clamp(1, total < 1 ? 1 : total);
      ultima = (o.hasta ?? total).clamp(primera, total < 1 ? 1 : total);
      if (total <= 0) ultima = 0;
    }
    final totalPaginas = ultima - primera + 1;
    if (totalPaginas <= 0) return ErrorCode.ERROR_WRONG_LABEL;

    for (var c = 1; c <= copias; c++) {
      for (var p = primera; p <= ultima; p++) {
        final copiaTxt = copias > 1 ? ' (copia $c de $copias)' : '';
        progreso(totalPaginas > 1
            ? 'Imprimiendo página ${p - primera + 1} de $totalPaginas$copiaTxt…'
            : 'Imprimiendo$copiaTxt…');
        final codigo = await _conReintento(() => lista != null
            ? printer.printFile(lista[p - 1])
            : printer.printPdfFile(ruta, p));
        if (codigo != ErrorCode.ERROR_NONE) return codigo;
      }
    }
    return ErrorCode.ERROR_NONE;
  }

  Future<ErrorCode> _conReintento(Future<PrinterStatus> Function() f) async {
    ErrorCode codigo;
    try {
      codigo = (await f()).errorCode;
    } catch (_) {
      codigo = ErrorCode.ERROR_COMMUNICATION_ERROR;
    }
    if (!_esConexion(codigo)) return codigo;
    await Future.delayed(const Duration(seconds: 2));
    try {
      return (await f()).errorCode;
    } catch (_) {
      return ErrorCode.ERROR_COMMUNICATION_ERROR;
    }
  }

  static bool _esConexion(ErrorCode c) =>
      c == ErrorCode.ERROR_COMMUNICATION_ERROR ||
      c == ErrorCode.ERROR_BROTHER_PRINTER_NOT_FOUND;

  /// Convierte cada página del PDF en imagen y le quita los márgenes blancos,
  /// para que al ajustarla a 102 mm el texto salga lo más grande posible.
  /// Las páginas en blanco se saltan.
  Future<List<String>> _paginasRecortadas(
      String ruta, int? desde, int? hasta) async {
    final tmp = await getTemporaryDirectory();
    final doc = await pdfx.PdfDocument.openFile(ruta);
    final salida = <String>[];
    try {
      final ini = (desde ?? 1).clamp(1, doc.pagesCount);
      final fin = (hasta ?? doc.pagesCount).clamp(ini, doc.pagesCount);
      for (var i = ini; i <= fin; i++) {
        final pagina = await doc.getPage(i);
        final escala = _anchoRender / pagina.width;
        final render = await pagina.render(
          width: pagina.width * escala,
          height: pagina.height * escala,
          format: pdfx.PdfPageImageFormat.png,
          backgroundColor: '#FFFFFF',
        );
        await pagina.close();
        if (render == null) throw Exception('No se pudo leer la página $i');
        final recortada = await compute(recortarMargenes, render.bytes);
        if (recortada == null) continue; // página en blanco
        final f = File('${tmp.path}/cabprint_pagina_$i.png');
        await f.writeAsBytes(recortada, flush: true);
        salida.add(f.path);
      }
    } finally {
      await doc.close();
    }
    if (salida.isEmpty) throw Exception('PDF sin contenido');
    return salida;
  }

  /// Traduce el resultado a luz + texto corto.
  void aplicar(ImpresoraRJ imp, ErrorCode c) {
    final (luz, texto) = traducir(c);
    imp
      ..luz = luz
      ..detalle = texto;
  }

  /// Mensajes para el conductor: nunca se muestran códigos del SDK.
  static (Luz, String) traducir(ErrorCode c) {
    const a = Luz.amarilla, r = Luz.roja;
    const mensajes = <String, (Luz, String)>{
      'ERROR_NONE': (Luz.verde, 'En línea'),
      'ERROR_PAPER_EMPTY': (a, 'Sin papel. Pon un rollo nuevo.'),
      'ERROR_FEED_OR_CASSETTE_EMPTY': (a, 'Sin papel. Pon un rollo nuevo.'),
      'ERROR_COVER_OPEN': (a, 'La tapa está abierta. Ciérrala hasta oír clic.'),
      'ERROR_PAPER_JAM': (a, 'Papel atascado. Abre la tapa y saca el papel.'),
      'ERROR_OVERHEAT': (a, 'Está demasiado caliente. Espera unos minutos.'),
      'ERROR_WRONG_LABEL': (a, 'El papel no es el correcto: usa rollo continuo de 102 mm.'),
      'ERROR_UNSUPPORTED_MEDIA': (a, 'El papel no es el correcto: usa rollo continuo de 102 mm.'),
      'ERROR_WRONG_CUSTOM_INFO': (a, 'El papel no es el correcto: usa rollo continuo de 102 mm.'),
      'ERROR_BATTERY_EMPTY': (a, 'Batería agotada. Conéctala al cable del camión.'),
      'ERROR_BATTERY_TROUBLE': (a, 'Problema con la batería. Conéctala al cable del camión.'),
      'ERROR_POWER_CABLE_UNPLUGGING': (a, 'Se desconectó la alimentación. Revisa el cable.'),
      'ERROR_HIGH_VOLTAGE_ADAPTER': (a, 'Cargador no compatible. Usa el cable del camión o el original de Brother.'),
      'ERROR_BUSY': (a, 'La impresora está ocupada. Espera unos segundos.'),
      'ERROR_BUFFER_FULL': (a, 'La impresora está ocupada. Espera unos segundos.'),
      'ERROR_CANCEL': (a, 'Impresión cancelada.'),
      'ERROR_FILE_NOT_FOUND': (a, 'No se encontró el documento. Vuelve a elegirlo.'),
      'ERROR_FILE_NOT_SUPPORTED': (a, 'Este archivo no se puede imprimir. Usa un PDF o una foto.'),
      'ERROR_SET_OVER_MARGIN': (a, 'El documento no cabe en el papel. Prueba "Ajustar al papel" en el botón +.'),
      'ERROR_MINIMUM_LENGTH_LIMIT': (a, 'El documento es demasiado pequeño para imprimirse.'),
      'ERROR_OUT_OF_MEMORY': (a, 'El documento es demasiado grande. Prueba a imprimir menos páginas (botón +).'),
      'ERROR_NOT_SAME_MODEL': (r, 'Esta impresora no es del modelo esperado. Vuelve a vincularla.'),
      'ERROR_NOT_MATCH_ADDRESS': (r, 'No se encuentra la impresora. Vuelve a vincularla.'),
      'ERROR_NO_ADDRESS': (r, 'No se encuentra la impresora. Vuelve a vincularla.'),
    };
    final m = mensajes[c.getName()];
    if (m != null) return m;
    if (_esConexion(c) || c.getName().contains('SOCKET') ||
        c.getName().contains('STREAM')) {
      return (r, 'Sin conexión. ¿Está encendida? ¿Hay otro móvil conectado a ella?');
    }
    return (r, 'No se pudo imprimir. Apaga y enciende la impresora y vuelve a intentarlo.');
  }
}

/// Quita los bordes blancos de una imagen PNG. Devuelve null si está en blanco.
/// Se ejecuta en segundo plano (compute) para no congelar la pantalla.
Uint8List? recortarMargenes(Uint8List png) {
  final im = img.decodePng(png);
  if (im == null) return png;
  const umbral = 200; // más oscuro que esto cuenta como contenido
  var minX = im.width, minY = im.height, maxX = -1, maxY = -1;
  for (var y = 0; y < im.height; y += 2) {
    for (var x = 0; x < im.width; x += 2) {
      final p = im.getPixel(x, y);
      final lum = 0.299 * p.r + 0.587 * p.g + 0.114 * p.b;
      if (lum < umbral) {
        if (x < minX) minX = x;
        if (x > maxX) maxX = x;
        if (y < minY) minY = y;
        if (y > maxY) maxY = y;
      }
    }
  }
  if (maxX < 0) return null; // página en blanco
  const margen = 16;
  final x0 = (minX - margen).clamp(0, im.width - 1);
  final y0 = (minY - margen).clamp(0, im.height - 1);
  final x1 = (maxX + margen).clamp(0, im.width - 1);
  final y1 = (maxY + margen).clamp(0, im.height - 1);
  final recorte = img.copyCrop(im,
      x: x0, y: y0, width: x1 - x0 + 1, height: y1 - y0 + 1);
  return Uint8List.fromList(img.encodePng(recorte, level: 1));
}
