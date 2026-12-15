import 'package:flutter/material.dart';

import 'estilo.dart';

const versionApp = '0.3.0';
const urlCodigo = 'github.com/leoDanAlCord17/impresion';

/// Página de texto sencilla: título + bloques (encabezado, párrafo).
class PaginaTexto extends StatelessWidget {
  const PaginaTexto({super.key, required this.titulo, required this.bloques});

  final String titulo;
  final List<(String, String)> bloques;

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: Text(titulo, style: estiloTitular(22))),
      body: ListView(
        padding: const EdgeInsets.fromLTRB(20, 8, 26, 32),
        children: [
          for (final (encabezado, texto) in bloques) ...[
            Bloque(
              sombra: 5,
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(encabezado, style: estiloTitular(18)),
                  const SizedBox(height: 8),
                  Text(texto, style: const TextStyle(fontSize: 17, height: 1.4)),
                ],
              ),
            ),
            const SizedBox(height: 18),
          ],
        ],
      ),
    );
  }
}

const paginaInstrucciones = PaginaTexto(
  titulo: 'Instrucciones',
  bloques: [
    (
      '1. Empareja la impresora (solo una vez)',
      'Enciende la impresora y activa su Bluetooth. Ve a Ajustes del móvil → Bluetooth y emparéjala. Saldrá como "RJ-4030_…" o "RJ-4230B_…". Si pide PIN, prueba 0000.'
    ),
    (
      '2. Elige la impresora',
      'Toca la impresora que vas a usar. Queda marcada con ✓ y la app la recuerda.'
    ),
    (
      '3. Imprime',
      'Abre el PDF del albarán → Compartir → CabPrint. Se imprime solo. También puedes pulsar "Elegir PDF e imprimir". Elige 1 o 2 copias antes de imprimir.'
    ),
    (
      'Reimprimir',
      'Si el ticket sale roto o necesitas otra copia, pulsa "Reimprimir". Vuelve a imprimir el último documento sin buscarlo.'
    ),
    (
      'Qué significa cada luz',
      'Verde: lista para imprimir.\nAmarilla: conectada, pero con un aviso (sin papel, tapa abierta, batería baja…).\nRoja: no responde. Revisa que esté encendida y que ningún otro móvil esté conectado a ella.\nGris: comprobando.\n\nLas luces se actualizan al abrir la app. Pulsa ⟳ para comprobar otra vez.'
    ),
    (
      'Si el papel sale en blanco',
      'Menú ☰ → "Imprimir ticket de prueba". Si la prueba también sale en blanco:\n• El rollo debe ir con la cara exterior hacia el cabezal.\n• En la impresora, el tipo de papel debe ser continuo, no "Die-cut" (Menú → Soportes → Detec. autom.).\n• Usa solo el cable del camión o el cargador original de Brother. Un cargador de móvil no da potencia suficiente.'
    ),
  ],
);

const paginaPrivacidad = PaginaTexto(
  titulo: 'Privacidad',
  bloques: [
    (
      'No recoge ningún dato',
      'Sin cuentas, sin publicidad y sin estadísticas de uso.'
    ),
    (
      'Nada sale del móvil',
      'La app no tiene permiso de Internet: no puede enviar nada a ningún servidor. Compruébalo en Ajustes → Aplicaciones → CabPrint → Permisos. El documento solo viaja por Bluetooth, del móvil a la impresora.'
    ),
    (
      'Qué guarda en el móvil',
      '• La impresora elegida y el número de copias.\n• Una copia del último documento impreso, para poder reimprimirlo. Se sustituye con cada impresión nueva.\n\nTodo se borra al desinstalar la app.'
    ),
    (
      'Permisos que usa',
      '"Dispositivos cercanos" (Bluetooth), para hablar con la impresora. En móviles con Android antiguo también puede pedir acceso a archivos, solo para que elijas el PDF.'
    ),
    (
      'Código libre',
      'Proyecto de código abierto con licencia MIT: cualquiera puede revisar, copiar o mejorar el código en $urlCodigo.\n\nUsa el SDK oficial de impresión de Brother (propiedad de Brother Industries) a través de la librería another_brother (licencia BSD).'
    ),
  ],
);

const paginaAcerca = PaginaTexto(
  titulo: 'Acerca de',
  bloques: [
    (
      'CabPrint',
      'Versión $versionApp\n\nImprime albaranes en PDF desde el móvil en impresoras Brother RJ-4030 y RJ-4230B por Bluetooth, sin apps de pago.'
    ),
    ('Autor', 'Leo Alvarez'),
    ('Código', urlCodigo),
  ],
);
