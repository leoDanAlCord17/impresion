import 'dart:async';
import 'dart:io';
import 'dart:math' as math;
import 'dart:typed_data';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:image/image.dart' as img;
import 'package:pdfx/pdfx.dart' as pdfx;

/// Luz del semáforo de cada impresora.
enum Luz { sinComprobar, comprobando, verde, amarilla, roja }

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
  int densidad = 0; // -5 (más claro) a +5 (más oscuro)

  /// Lo que se recuerda entre usos (el rango de páginas no: es de cada vez).
  Map<String, Object> aMapa() => {
        'copias': copias,
        'horizontal': horizontal,
        'ajustarAncho': ajustarAncho,
        'recortarMargenes': recortarMargenes,
        'oscuridad': densidad,
      };

  static Opciones deMapa(Map<String, Object?> m) => Opciones()
    ..copias = (m['copias'] as int?) ?? 1
    ..horizontal = (m['horizontal'] as bool?) ?? false
    ..ajustarAncho = (m['ajustarAncho'] as bool?) ?? true
    ..recortarMargenes = (m['recortarMargenes'] as bool?) ?? true
    ..densidad = (m['oscuridad'] as int?) ?? 0;

  /// Resumen corto de lo que no está por defecto, para mostrarlo en pantalla.
  String resumen() {
    final partes = <String>[
      if (desde != null || hasta != null)
        'Páginas ${desde ?? 1}–${hasta ?? 'fin'}',
      if (horizontal) 'Horizontal',
      if (!ajustarAncho) 'Tamaño real',
      if (!recortarMargenes) 'Con márgenes',
      if (densidad != 0) 'Oscuridad ${densidad > 0 ? '+' : ''}$densidad',
    ];
    return partes.join(' · ');
  }
}

/// Habla con las impresoras Brother RJ por Bluetooth con código propio:
/// los comandos "raster" que Brother documenta para estos modelos.
/// No usa ninguna librería de Brother.
class ServicioImpresoras {
  static const _canal = MethodChannel('cabprint/bluetooth');

  /// Ancho al que se renderiza cada página del PDF.
  static const _anchoRender = 1700.0;

  /// Impresoras RJ compatibles ya vinculadas al móvil.
  Future<List<ImpresoraRJ>> buscarEmparejadas() async {
    final l = await _canal.invokeListMethod<Map>('emparejadas') ?? [];
    return [for (final m in l) ImpresoraRJ('${m['nombre']}', '${m['mac']}')];
  }

  /// Pregunta a la impresora cómo está y actualiza su luz y su batería.
  Future<void> comprobar(ImpresoraRJ imp) async {
    imp
      ..luz = Luz.comprobando
      ..detalle = 'Comprobando…';
    Uint8List? st;
    for (var intento = 0; intento < 2 && st == null; intento++) {
      try {
        st = await _canal.invokeMethod<Uint8List>('estado', {'mac': imp.mac});
      } on PlatformException catch (e) {
        if (intento == 1) {
          _poner(imp, e.code == 'timeout'
              ? (Luz.roja, 'No responde')
              : (Luz.roja, 'Sin conexión'));
          return;
        }
        await Future.delayed(const Duration(seconds: 2));
      }
    }
    _leerEstado(imp, st!);
    if (imp.luz == Luz.verde && (imp.bateria ?? 100) <= 20) {
      imp
        ..luz = Luz.amarilla
        ..detalle = 'Batería baja';
    }
  }

  void _poner(ImpresoraRJ imp, (Luz, String) r) => imp
    ..luz = r.$1
    ..detalle = r.$2;

  /// Lee la respuesta de 32 bytes del comando de estado. Devuelve el mensaje
  /// de error para el conductor, o null si está bien.
  String? _leerEstado(ImpresoraRJ imp, Uint8List b) {
    if (b.length < 32) {
      _poner(imp, (Luz.roja, 'No responde'));
      return 'La impresora no responde. Apágala y enciéndela y vuelve a intentarlo.';
    }
    const niveles = {0: 100, 1: 50, 2: 20, 3: 5};
    imp.bateria = niveles[b[6]];
    final e1 = b[8], e2 = b[9];
    const a = Luz.amarilla;
    final (Luz, String)? r = switch (true) {
      _ when e1 & 0x03 != 0 || e2 & 0x01 != 0 =>
        (a, 'Sin papel. Pon un rollo nuevo.'),
      _ when e2 & 0x10 != 0 => (a, 'La tapa está abierta. Ciérrala hasta oír clic.'),
      _ when e2 & 0x40 != 0 =>
        (a, 'El papel no avanza. Abre la tapa y colócalo bien.'),
      _ when e2 & 0x20 != 0 => (a, 'Está demasiado caliente. Espera unos minutos.'),
      _ when e1 & 0x08 != 0 =>
        (a, 'Batería agotada. Conéctala al cable del camión.'),
      _ when e1 & 0x10 != 0 || e2 & 0x02 != 0 =>
        (a, 'La impresora está ocupada. Espera unos segundos.'),
      _ when e1 & 0x20 != 0 => (Luz.roja, 'La impresora se está apagando.'),
      _ when e2 & 0x84 != 0 => (Luz.roja,
          'Error de la impresora. Apágala y enciéndela y vuelve a intentarlo.'),
      _ => null,
    };
    if (r != null) {
      _poner(imp, r);
      return r.$2;
    }
    if (b[11] == 0x4B) {
      const m = 'La impresora está configurada para etiquetas. En la impresora: '
          'Configuración → Tipo de papel → Rollo continuo (o Detec. autom.).';
      _poner(imp, (a, 'Configurada para etiquetas'));
      return m;
    }
    _poner(imp, (Luz.verde, 'En línea'));
    return null;
  }

  /// Imprime un PDF o una imagen según [o]. Devuelve null si salió bien, o el
  /// mensaje para el conductor si no.
  Future<String?> imprimir(
    ImpresoraRJ imp,
    String ruta,
    Opciones o,
    void Function(String) progreso,
  ) async {
    progreso('Preparando documento…');
    final List<Uint8List> paginas;
    try {
      paginas = ruta.toLowerCase().endsWith('.pdf')
          ? await _renderizarPdf(ruta, o)
          : [await File(ruta).readAsBytes()];
    } catch (_) {
      return 'No se pudo leer el documento. Prueba a abrirlo de nuevo y compartirlo con CabPrint.';
    }
    if (paginas.isEmpty) {
      return 'El documento está en blanco o no tiene esas páginas.';
    }
    final trabajo = await compute(crearTrabajo, (
      paginas: paginas,
      copias: o.copias,
      horizontal: o.horizontal,
      ajustar: o.ajustarAncho,
      recortar: o.recortarMargenes,
      umbral: -o.densidad * 8,
    ));
    if (trabajo == null) return 'El documento está en blanco.';

    final total = paginas.length * o.copias;
    progreso(total > 1 ? 'Imprimiendo $total páginas…' : 'Imprimiendo…');
    for (var intento = 0; intento < 2; intento++) {
      try {
        final r = await _canal.invokeMapMethod<String, Object?>(
            'imprimir', {'mac': imp.mac, 'datos': trabajo});
        final antes = r?['antes'] as Uint8List?;
        if (antes != null) {
          final error = _leerEstado(imp, antes);
          if (error != null) return error; // no se envió nada
        }
        final fin = r?['fin'] as Uint8List?;
        if (fin != null && fin.length >= 32 && fin[18] == 0x02) {
          return _leerEstado(imp, fin) ??
              'No se pudo imprimir. Apaga y enciende la impresora y vuelve a intentarlo.';
        }
        _poner(imp, (Luz.verde, 'En línea'));
        return null;
      } on PlatformException catch (e) {
        if (e.code == 'enviado') {
          _poner(imp, (Luz.roja, 'Sin conexión'));
          return 'Se cortó la conexión mientras imprimía. Revisa el papel y vuelve a intentarlo.';
        }
        if (intento == 0) {
          progreso('Reintentando la conexión…');
          await Future.delayed(const Duration(seconds: 2));
        }
      }
    }
    _poner(imp, (Luz.roja, 'Sin conexión'));
    return 'Sin conexión. ¿Está encendida? ¿Hay otro móvil conectado a ella?';
  }

  /// Convierte cada página del rango del PDF en imagen PNG.
  Future<List<Uint8List>> _renderizarPdf(String ruta, Opciones o) async {
    final doc = await pdfx.PdfDocument.openFile(ruta);
    final salida = <Uint8List>[];
    try {
      final ini = (o.desde ?? 1).clamp(1, doc.pagesCount);
      final fin = (o.hasta ?? doc.pagesCount).clamp(ini, doc.pagesCount);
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
        if (render != null) salida.add(render.bytes);
      }
    } finally {
      await doc.close();
    }
    return salida;
  }
}

/// Puntos del cabezal (RJ-4030 y RJ-4230B): 832, de los que 788 imprimen en
/// rollo de 102 mm, con 22 de margen a cada lado.
const _bayer = [
  [0, 32, 8, 40, 2, 34, 10, 42],
  [48, 16, 56, 24, 50, 18, 58, 26],
  [12, 44, 4, 36, 14, 46, 6, 38],
  [60, 28, 52, 20, 62, 30, 54, 22],
  [3, 35, 11, 43, 1, 33, 9, 41],
  [51, 19, 59, 27, 49, 17, 57, 25],
  [15, 47, 7, 39, 13, 45, 5, 37],
  [63, 31, 55, 23, 61, 29, 53, 21],
];

const _pines = 832, _util = 788, _margen = 22, _bytesLinea = _pines ~/ 8;

typedef DatosTrabajo = ({
  List<Uint8List> paginas,
  int copias,
  bool horizontal,
  bool ajustar,
  bool recortar,
  int umbral, // desplazamiento de oscuridad
});

/// Crea los bytes que entiende la impresora (modo raster). Se ejecuta en
/// segundo plano. Devuelve null si todas las páginas están en blanco.
Uint8List? crearTrabajo(DatosTrabajo d) {
  final lineas = <List<Uint8List?>>[];
  for (final png in d.paginas) {
    var im = img.decodeImage(png);
    if (im == null) continue;
    if (d.recortar) {
      final r = _recorte(im);
      if (r == null) continue; // página en blanco
      im = r;
    }
    if (d.horizontal) im = img.copyRotate(im, angle: 90);
    if (d.ajustar || im.width > _util) {
      im = img.copyResize(im,
          width: _util, interpolation: img.Interpolation.average);
    }
    final x0 = _margen + (_util - im.width) ~/ 2;
    final w = im.width, h = im.height;
    // Igual que el SDK de Brother (modo por defecto PATTERNDITHER): tramado
    // ordenado con una matriz de Bayer 8×8. Da una trama regular y limpia,
    // sin los "gusanos" de la difusión de error, y aguanta mejor que el punto
    // térmico engorde. Lo casi blanco y lo casi negro quedan puros (texto
    // nítido) y se aclaran un poco los medios tonos para compensar ese engorde.
    final lo = 30 + d.umbral, hi = 230 + d.umbral;
    final lut = Uint8List(256);
    for (var v = 0; v < 256; v++) {
      final t = ((v - lo) / (hi - lo)).clamp(0.0, 1.0);
      lut[v] = (255 * math.pow(t, 0.8)).round();
    }
    final pag = <Uint8List?>[];
    for (var y = 0; y < h; y++) {
      final linea = Uint8List(_bytesLinea);
      var vacia = true;
      final fila = _bayer[y & 7];
      for (var x = 0; x < w; x++) {
        final p = im.getPixel(x, y);
        final al = p.a / p.maxChannelValue;
        final lum = (0.299 * p.r + 0.587 * p.g + 0.114 * p.b) * al + 255 * (1 - al);
        final gris = lut[lum.round().clamp(0, 255)];
        if (gris < fila[x & 7] * 4 + 2) {
          // El primer pin del cabezal está a la derecha: se invierte el orden
          // para que no salga en espejo.
          final pin = _pines - 1 - (x0 + x);
          linea[pin >> 3] |= 0x80 >> (pin & 7);
          vacia = false;
        }
      }
      pag.add(vacia ? null : linea);
    }
    lineas.add(pag);
  }
  if (lineas.isEmpty) return null;

  final b = BytesBuilder();
  final todas = [for (var c = 0; c < d.copias; c++) ...lineas];
  for (var i = 0; i < todas.length; i++) {
    final pag = todas[i];
    final n = pag.length;
    b.add([0x1B, 0x69, 0x61, 0x01]); // modo raster
    b.add([
      0x1B, 0x69, 0x7A, // información de impresión
      0x86, 0x0A, 0x66, 0x00, // rollo continuo de 102 mm
      n & 0xFF, (n >> 8) & 0xFF, (n >> 16) & 0xFF, (n >> 24) & 0xFF,
      i == 0 ? 0 : 1, 0,
    ]);
    b.add([0x1B, 0x69, 0x64, 0x18, 0x00]); // avance final: 3 mm
    b.add([0x4D, 0x02]); // compresión TIFF
    for (final l in pag) {
      if (l == null) {
        b.addByte(0x5A); // línea en blanco
      } else {
        final c = _packBits(l);
        b.add([0x67, 0x00, c.length]);
        b.add(c);
      }
    }
    b.addByte(i == todas.length - 1 ? 0x1A : 0x0C);
  }
  return b.toBytes();
}

/// Compresión TIFF (PackBits) de una línea.
Uint8List _packBits(Uint8List d) {
  final o = BytesBuilder();
  var i = 0;
  while (i < d.length) {
    var j = i + 1;
    while (j < d.length && d[j] == d[i] && j - i < 128) {
      j++;
    }
    if (j - i >= 2) {
      o.add([257 - (j - i), d[i]]);
      i = j;
    } else {
      var k = i + 1;
      while (k < d.length && k - i < 128 &&
          !(k + 1 < d.length && d[k] == d[k + 1])) {
        k++;
      }
      o.addByte(k - i - 1);
      o.add(d.sublist(i, k));
      i = k;
    }
  }
  return o.toBytes();
}

/// Quita los bordes blancos. Devuelve null si la imagen está en blanco.
img.Image? _recorte(img.Image im) {
  const umbral = 200; // más oscuro que esto cuenta como contenido
  var minX = im.width, minY = im.height, maxX = -1, maxY = -1;
  for (var y = 0; y < im.height; y += 2) {
    for (var x = 0; x < im.width; x += 2) {
      final p = im.getPixel(x, y);
      if (p.a < p.maxChannelValue / 2) continue;
      final lum = 0.299 * p.r + 0.587 * p.g + 0.114 * p.b;
      if (lum < umbral) {
        if (x < minX) minX = x;
        if (x > maxX) maxX = x;
        if (y < minY) minY = y;
        if (y > maxY) maxY = y;
      }
    }
  }
  if (maxX < 0) return null;
  const margen = 16;
  final x0 = (minX - margen).clamp(0, im.width - 1);
  final y0 = (minY - margen).clamp(0, im.height - 1);
  final x1 = (maxX + margen).clamp(0, im.width - 1);
  final y1 = (maxY + margen).clamp(0, im.height - 1);
  return img.copyCrop(im, x: x0, y: y0, width: x1 - x0 + 1, height: y1 - y0 + 1);
}
