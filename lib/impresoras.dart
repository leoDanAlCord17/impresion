import 'dart:async';

import 'package:another_brother/custom_paper.dart';
import 'package:another_brother/printer_info.dart';

/// Luz del semáforo de cada impresora.
enum Luz { comprobando, verde, amarilla, roja }

class ImpresoraRJ {
  ImpresoraRJ(this.nombre, this.mac);

  final String nombre;
  final String mac;
  Luz luz = Luz.comprobando;
  String detalle = 'Comprobando…';

  bool get es4230 => nombre.contains('4230');
}

/// Habla con las impresoras Brother RJ por Bluetooth (SDK oficial de Brother).
class ServicioImpresoras {
  /// Brother nombra el Bluetooth "RJ-4030_1234", "RJ-4230B_5893", etc.
  static const _modelos = ['RJ-4030', 'RJ-4230B'];

  /// Impresoras RJ compatibles emparejadas en Ajustes → Bluetooth.
  Future<List<ImpresoraRJ>> buscarEmparejadas() async {
    final printer = Printer();
    await printer.setPrinterInfo(PrinterInfo()
      ..printerModel = Model.RJ_4030
      ..port = Port.BLUETOOTH);
    final lista = await printer.getBluetoothPrinters(_modelos);
    return [for (final p in lista) ImpresoraRJ(p.modelName, p.macAddress)];
  }

  PrinterInfo _info(ImpresoraRJ imp) => PrinterInfo()
    ..printerModel = imp.es4230 ? Model.RJ_4230B : Model.RJ_4030
    ..port = Port.BLUETOOTH
    ..macAddress = imp.mac
    ..printMode = PrintMode.FIT_TO_PAGE
    ..isAutoCut = false
    ..numberOfCopies = 1
    ..rjDensity = 5
    // Rollo continuo de 102 mm (4").
    ..binCustomPaper =
        imp.es4230 ? BinPaper_RJ4230.RD_W4in : BinPaper_RJ4030.RD_W4in;

  /// Pregunta a la impresora cómo está y actualiza su luz.
  Future<void> comprobar(ImpresoraRJ imp) async {
    imp
      ..luz = Luz.comprobando
      ..detalle = 'Comprobando…';
    try {
      final printer = Printer();
      await printer.setPrinterInfo(_info(imp));
      final estado = await printer
          .getPrinterStatus()
          .timeout(const Duration(seconds: 20));
      aplicar(imp, estado.errorCode);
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

  /// Imprime un PDF (todas sus páginas) o una imagen.
  Future<ErrorCode> imprimir(
    ImpresoraRJ imp,
    String ruta,
    void Function(String) progreso,
  ) async {
    final printer = Printer();
    await printer.setPrinterInfo(_info(imp));

    if (!ruta.toLowerCase().endsWith('.pdf')) {
      progreso('Imprimiendo…');
      return (await printer.printFile(ruta)).errorCode;
    }

    final paginas = await printer.getPdfFilePages(ruta);
    if (paginas <= 0) return ErrorCode.ERROR_WRONG_LABEL;
    for (var p = 1; p <= paginas; p++) {
      progreso('Imprimiendo página $p de $paginas…');
      final estado = await printer.printPdfFile(ruta, p);
      if (estado.errorCode != ErrorCode.ERROR_NONE) return estado.errorCode;
    }
    return ErrorCode.ERROR_NONE;
  }

  /// Traduce el resultado a luz + texto corto.
  void aplicar(ImpresoraRJ imp, ErrorCode c) {
    final (luz, texto) = traducir(c);
    imp
      ..luz = luz
      ..detalle = texto;
  }

  static (Luz, String) traducir(ErrorCode c) {
    if (c == ErrorCode.ERROR_NONE) return (Luz.verde, 'En línea');
    if (c == ErrorCode.ERROR_PAPER_EMPTY) return (Luz.amarilla, 'Sin papel');
    if (c == ErrorCode.ERROR_COVER_OPEN) return (Luz.amarilla, 'Tapa abierta');
    if (c == ErrorCode.ERROR_PAPER_JAM) return (Luz.amarilla, 'Papel atascado');
    if (c == ErrorCode.ERROR_OVERHEAT) {
      return (Luz.amarilla, 'Demasiado caliente, espera un poco');
    }
    if (c == ErrorCode.ERROR_WRONG_LABEL) {
      return (Luz.amarilla, 'Papel incorrecto (debe ser continuo de 102 mm)');
    }
    if (c == ErrorCode.ERROR_BATTERY_EMPTY ||
        c == ErrorCode.ERROR_BATTERY_TROUBLE) {
      return (Luz.amarilla, 'Batería agotada o con fallo');
    }
    if (c == ErrorCode.ERROR_COMMUNICATION_ERROR ||
        c == ErrorCode.ERROR_BROTHER_PRINTER_NOT_FOUND) {
      return (Luz.roja, 'Sin conexión');
    }
    return (Luz.roja, 'Error: ${c.getName()}');
  }
}
