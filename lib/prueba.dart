import 'dart:io';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:path_provider/path_provider.dart';

/// Dibuja un ticket de prueba (texto, barra negra y franjas) y lo guarda
/// como PNG temporal. Sirve para saber en segundos si fallan la impresora
/// y el papel, o el documento.
Future<String> crearTicketPrueba(String impresora) async {
  const w = 800.0, h = 640.0;
  final rec = ui.PictureRecorder();
  final c = Canvas(rec);
  final negro = Paint()..color = Colors.black;
  c.drawRect(const Rect.fromLTWH(0, 0, w, h), Paint()..color = Colors.white);

  double texto(String t, double y, double size, {String familia = 'SpaceGrotesk', Color color = Colors.black, double x = 30}) {
    final tp = TextPainter(
      text: TextSpan(
        text: t,
        style: TextStyle(color: color, fontSize: size, fontFamily: familia, height: 1.2),
      ),
      textDirection: TextDirection.ltr,
    )..layout(maxWidth: w - 60);
    tp.paint(c, Offset(x, y));
    return y + tp.height;
  }

  // Logo
  c.drawRect(const Rect.fromLTWH(30, 30, 200, 80), negro);
  texto('CAB', 42, 52, familia: 'ArchivoBlack', color: Colors.white, x: 46);
  c.drawRect(
    const Rect.fromLTWH(232, 32, 250, 76),
    Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = 5,
  );
  texto('PRINT', 42, 52, familia: 'ArchivoBlack', x: 250);

  final ahora = DateTime.now();
  String dos(int n) => n.toString().padLeft(2, '0');
  var y = texto('TICKET DE PRUEBA', 140, 46, familia: 'ArchivoBlack');
  y = texto('Impresora: $impresora', y + 12, 30);
  y = texto(
    'Fecha: ${dos(ahora.day)}/${dos(ahora.month)}/${ahora.year}  ${dos(ahora.hour)}:${dos(ahora.minute)}',
    y + 4,
    30,
  );

  // Barra negra completa: si sale gris o con huecos, falla el cabezal,
  // el papel o la alimentación.
  c.drawRect(Rect.fromLTWH(30, y + 20, w - 60, 60), negro);
  // Franjas para ver si todo el ancho del cabezal imprime.
  for (var i = 0; i < 20; i++) {
    c.drawRect(Rect.fromLTWH(30 + i * 37.0, y + 100, 18, 40), negro);
  }
  texto(
    'Si lees esto bien y la barra sale negra de lado a lado, la impresora y el papel funcionan.',
    y + 160,
    28,
  );

  final imagen = await rec.endRecording().toImage(w.toInt(), h.toInt());
  final datos = await imagen.toByteData(format: ui.ImageByteFormat.png);
  final tmp = await getTemporaryDirectory();
  final f = File('${tmp.path}/cabprint_prueba.png');
  await f.writeAsBytes(datos!.buffer.asUint8List(), flush: true);
  return f.path;
}
