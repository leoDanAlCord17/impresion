import 'package:flutter/material.dart';

import 'estilo.dart';

const versionApp = '0.7.0';
const urlCodigo = 'github.com/leoDanAlCord17/impresion';

/// Página de texto sencilla: título + bloques (encabezado, párrafo).
class PaginaTexto extends StatelessWidget {
  const PaginaTexto({super.key, required this.titulo, required this.bloques});

  final String titulo;
  /// Cada bloque: encabezado + texto (String) o un widget propio.
  final List<(String, Object)> bloques;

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
                  texto is Widget
                      ? texto
                      : Text('$texto',
                          style: const TextStyle(fontSize: 17, height: 1.4)),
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
      'Enciende la impresora y activa su Bluetooth. En la app pulsa "Vincular impresora" (o menú ☰ → Vincular una impresora) y toca la tuya: sus 4 últimos números deben coincidir con la etiqueta de la impresora. Android te pedirá confirmar; si pide PIN, prueba 0000.'
    ),
    (
      '2. Elige la impresora',
      'Toca la impresora que vas a usar. Queda marcada con ✓ y la app la recuerda.'
    ),
    (
      '3. Imprime',
      'Abre el PDF del albarán → Compartir → CabPrint. Se imprime solo. También puedes pulsar "Elegir PDF e imprimir". Elige el número de copias antes de imprimir, o pulsa + para más opciones (más copias, páginas, orientación, márgenes, oscuridad).'
    ),
    (
      'Reimprimir',
      'Después de imprimir aparece el botón "Reimprimir": vuelve a imprimir el último documento sin buscarlo, si el ticket sale roto o necesitas otra copia. Si cambias de impresora, de copias o de opciones, el botón desaparece.'
    ),
    (
      'Qué significa cada luz',
      Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          _Luz(verde, 'Verde', 'Lista para imprimir.'),
          _Luz(ambar, 'Amarilla',
              'Conectada, pero con un aviso: sin papel, tapa abierta, batería baja…'),
          _Luz(rojo, 'Roja',
              'No responde. Revisa que esté encendida y que ningún otro móvil esté conectado a ella.'),
          _Luz(null, 'Girando', 'Comprobando.'),
          SizedBox(height: 6),
          Text(
            'Las luces se actualizan al abrir la app. Para comprobar otra vez, pulsa el botón de recargar (arriba a la derecha).',
            style: TextStyle(fontSize: 17, height: 1.4),
          ),
        ],
      ),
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
      '• La impresora elegida y las opciones de impresión.\n• Una copia del último documento impreso, solo para poder reimprimirlo. Se borra la próxima vez que abres la app.\n\nTodo se borra al desinstalar la app.'
    ),
    (
      'Permisos que usa',
      '"Dispositivos cercanos" (Bluetooth), para buscar y hablar con la impresora.\n\nEn móviles con Android 11 o anterior, Android también exige el permiso de ubicación para buscar impresoras cercanas. La app no usa ni guarda tu ubicación. En esos móviles también puede pedir acceso a archivos, solo para que elijas el PDF.'
    ),
    (
      'Código libre',
      'Proyecto de código abierto con licencia MIT: cualquiera puede revisar, copiar o mejorar el código en $urlCodigo.\n\nTodo el código es propio: imprime enviando a la impresora los comandos que Brother documenta para estos modelos, sin incluir ninguna librería de Brother. Brother y RJ son marcas de Brother Industries, Ltd.; CabPrint no está afiliada a Brother.'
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

/// Una luz del semáforo con su nombre y explicación (para Instrucciones).
class _Luz extends StatelessWidget {
  const _Luz(this.color, this.nombre, this.texto);

  final Color? color; // null = comprobando (rueda girando)
  final String nombre;
  final String texto;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 12),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Padding(
            padding: const EdgeInsets.only(top: 1),
            child: color == null
                ? const SizedBox(
                    width: 26,
                    height: 26,
                    child: Padding(
                      padding: EdgeInsets.all(3),
                      child: CircularProgressIndicator(strokeWidth: 3),
                    ),
                  )
                : Container(
                    width: 26,
                    height: 26,
                    decoration: BoxDecoration(
                      color: color,
                      shape: BoxShape.circle,
                      border: Border.all(color: tinta, width: 3),
                    ),
                  ),
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Text.rich(
              TextSpan(children: [
                TextSpan(
                    text: '$nombre: ',
                    style: const TextStyle(fontWeight: FontWeight.w700)),
                TextSpan(text: texto),
              ]),
              style: const TextStyle(fontSize: 17, height: 1.4),
            ),
          ),
        ],
      ),
    );
  }
}
