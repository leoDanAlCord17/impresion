import 'package:flutter/material.dart';

const versionApp = '0.2.0';
const urlCodigo = 'github.com/leoDanAlCord17/impresion';

/// Página de texto sencilla: título + bloques (encabezado, párrafo).
class PaginaTexto extends StatelessWidget {
  const PaginaTexto({super.key, required this.titulo, required this.bloques});

  final String titulo;
  final List<(String, String)> bloques;

  @override
  Widget build(BuildContext context) {
    final t = Theme.of(context).textTheme;
    return Scaffold(
      appBar: AppBar(title: Text(titulo)),
      body: ListView(
        padding: const EdgeInsets.all(20),
        children: [
          for (final (encabezado, texto) in bloques) ...[
            Text(encabezado, style: t.titleMedium),
            const SizedBox(height: 6),
            Text(texto, style: t.bodyLarge),
            const SizedBox(height: 20),
          ],
        ],
      ),
    );
  }
}

final paginaInstrucciones = PaginaTexto(
  titulo: 'Instrucciones',
  bloques: const [
    (
      '1. Empareja la impresora (solo una vez)',
      'Enciende la impresora y activa su Bluetooth. Ve a Ajustes del móvil → Bluetooth y emparéjala. Saldrá como "RJ-4030_…" o "RJ-4230B_…". Si pide PIN, prueba 0000.'
    ),
    (
      '2. Elige la impresora',
      'En la pantalla principal toca la impresora que quieres usar. Queda marcada y la app la recuerda.'
    ),
    (
      '3. Imprime',
      'Abre el PDF del albarán → Compartir → Imprimir CTC. Se imprime solo. También puedes pulsar "Elegir PDF e imprimir" dentro de la app.'
    ),
    (
      'Qué significa cada luz',
      '🟢 Verde: en línea, lista para imprimir.\n🟡 Amarilla: conectada pero con un aviso (sin papel, tapa abierta, batería…).\n🔴 Roja: no responde. Revisa que esté encendida y que ningún otro móvil esté conectado a ella.\n⚪ Gris: comprobando.\n\nPulsa ⟳ arriba para comprobar de nuevo.'
    ),
    (
      'Si sale el papel en blanco',
      '• El rollo debe ir con la cara exterior hacia el cabezal.\n• En la impresora, el tipo de papel debe ser continuo, no "Die-cut" (Menú → Soportes → Detec. autom.).\n• Usa solo el cargador del camión o el adaptador original de Brother. Un cargador de móvil u otro genérico no da potencia suficiente y la impresión sale en blanco.'
    ),
  ],
);

final paginaPrivacidad = PaginaTexto(
  titulo: 'Privacidad y código libre',
  bloques: const [
    (
      'No recoge ningún dato',
      'La app no tiene cuentas, ni publicidad, ni estadísticas de uso. No guarda tus documentos: solo los lee en el momento de imprimirlos.'
    ),
    (
      'Nada sale del móvil',
      'La app no tiene permiso de Internet, así que no puede enviar nada a ningún servidor. Puedes comprobarlo en Ajustes → Aplicaciones → Imprimir CTC → Permisos. El documento solo viaja por Bluetooth, directamente del móvil a la impresora.'
    ),
    (
      'Qué guarda en el móvil',
      'Solo la impresora que elegiste, para recordarla la próxima vez. Se borra al desinstalar la app.'
    ),
    (
      'Permisos que usa',
      '"Dispositivos cercanos" (Bluetooth), para hablar con la impresora. En móviles con Android antiguo también puede pedir acceso a archivos, solo para que elijas el PDF.'
    ),
    (
      'Código libre',
      'Es un proyecto de código abierto con licencia MIT: cualquiera puede revisar, copiar o mejorar el código en $urlCodigo.\n\nUsa el SDK oficial de impresión de Brother (propiedad de Brother Industries) a través de la librería another_brother (licencia BSD).'
    ),
  ],
);

final paginaAcerca = PaginaTexto(
  titulo: 'Acerca de',
  bloques: const [
    (
      'Imprimir CTC',
      'Versión $versionApp\n\nImprime albaranes en PDF desde el móvil en impresoras Brother RJ-4030 y RJ-4230B por Bluetooth, sin apps de pago.'
    ),
    ('Autor', 'Leo Alvarez'),
    ('Código', urlCodigo),
  ],
);
