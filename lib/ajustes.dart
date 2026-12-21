import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import 'estilo.dart';
import 'impresoras.dart';

/// Casilla de opción estilo bloque: negra si está activa.
class Opcion extends StatelessWidget {
  const Opcion({
    super.key,
    required this.texto,
    required this.activa,
    this.onTap,
    this.etiqueta,
    this.grande = true,
  });

  final String texto;
  final bool activa;
  final VoidCallback? onTap;
  final String? etiqueta;
  final bool grande;

  @override
  Widget build(BuildContext context) {
    return Bloque(
      color: activa ? tinta : blanco,
      sombra: activa ? 0 : 4,
      onTap: onTap,
      etiqueta: etiqueta ?? texto,
      padding: EdgeInsets.symmetric(
        horizontal: grande ? 18 : 14,
        vertical: grande ? 8 : 10,
      ),
      child: Text(
        texto,
        style: grande
            ? estiloTitular(22, color: activa ? blanco : tinta)
            : TextStyle(
                fontSize: 15,
                fontWeight: FontWeight.w700,
                color: activa ? blanco : tinta,
              ),
      ),
    );
  }
}

/// Hoja con todas las opciones de impresión (se abre con el botón +).
class HojaAjustes extends StatefulWidget {
  const HojaAjustes({super.key, required this.opciones});

  final Opciones opciones;

  @override
  State<HojaAjustes> createState() => _HojaAjustesState();
}

class _HojaAjustesState extends State<HojaAjustes> {
  Opciones get o => widget.opciones;
  late final _desde = TextEditingController(text: o.desde?.toString() ?? '');
  late final _hasta = TextEditingController(text: o.hasta?.toString() ?? '');
  late bool _rango = o.desde != null || o.hasta != null;

  @override
  void dispose() {
    _desde.dispose();
    _hasta.dispose();
    super.dispose();
  }

  void _aplicarRango() {
    o.desde = _rango ? int.tryParse(_desde.text) : null;
    o.hasta = _rango ? int.tryParse(_hasta.text) : null;
    if (o.desde != null && o.desde! < 1) o.desde = 1;
    if (o.desde != null && o.hasta != null && o.hasta! < o.desde!) {
      o.hasta = o.desde;
    }
  }

  void _restablecer() {
    setState(() {
      final d = Opciones();
      o
        ..copias = d.copias
        ..horizontal = d.horizontal
        ..ajustarAncho = d.ajustarAncho
        ..recortarMargenes = d.recortarMargenes
        ..densidad = d.densidad;
      _rango = false;
      _desde.clear();
      _hasta.clear();
    });
  }

  Widget _fila(String titulo, List<Widget> opciones) => Padding(
        padding: const EdgeInsets.only(bottom: 18),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(titulo, style: estiloTitular(14)),
            const SizedBox(height: 10),
            Wrap(spacing: 12, runSpacing: 12, children: opciones),
          ],
        ),
      );

  Widget _numero(TextEditingController c, String label) => SizedBox(
        width: 110,
        child: TextField(
          controller: c,
          keyboardType: TextInputType.number,
          inputFormatters: [FilteringTextInputFormatter.digitsOnly],
          style: const TextStyle(fontSize: 18, fontWeight: FontWeight.w700),
          decoration: InputDecoration(
            labelText: label,
            filled: true,
            fillColor: blanco,
            border: const OutlineInputBorder(
              borderRadius: BorderRadius.zero,
              borderSide: BorderSide(color: tinta, width: 3),
            ),
            enabledBorder: const OutlineInputBorder(
              borderRadius: BorderRadius.zero,
              borderSide: BorderSide(color: tinta, width: 3),
            ),
            focusedBorder: const OutlineInputBorder(
              borderRadius: BorderRadius.zero,
              borderSide: BorderSide(color: tinta, width: 3),
            ),
          ),
        ),
      );

  @override
  Widget build(BuildContext context) {
    return Container(
      decoration: const BoxDecoration(
        border: Border(top: BorderSide(color: tinta, width: 3)),
      ),
      padding: EdgeInsets.only(
        bottom: MediaQuery.of(context).viewInsets.bottom,
      ),
      child: SafeArea(
        child: SingleChildScrollView(
          padding: const EdgeInsets.fromLTRB(20, 20, 24, 20),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text('Opciones de impresión', style: estiloTitular(22)),
              const SizedBox(height: 20),
              _fila('COPIAS', [
                Opcion(
                  texto: '–',
                  activa: false,
                  etiqueta: 'Una copia menos',
                  onTap: o.copias > 1 ? () => setState(() => o.copias--) : null,
                ),
                Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 6),
                  child: Text('${o.copias}', style: estiloTitular(28)),
                ),
                Opcion(
                  texto: '+',
                  activa: false,
                  etiqueta: 'Una copia más',
                  onTap: o.copias < 10 ? () => setState(() => o.copias++) : null,
                ),
              ]),
              _fila('PÁGINAS', [
                Opcion(
                  texto: 'Todas',
                  grande: false,
                  activa: !_rango,
                  onTap: () => setState(() => _rango = false),
                ),
                Opcion(
                  texto: 'Elegir',
                  grande: false,
                  activa: _rango,
                  onTap: () => setState(() => _rango = true),
                ),
              ]),
              if (_rango)
                Padding(
                  padding: const EdgeInsets.only(bottom: 18),
                  child: Row(
                    children: [
                      _numero(_desde, 'Desde'),
                      const SizedBox(width: 14),
                      _numero(_hasta, 'Hasta'),
                    ],
                  ),
                ),
              _fila('ORIENTACIÓN', [
                Opcion(
                  texto: 'Vertical',
                  grande: false,
                  activa: !o.horizontal,
                  onTap: () => setState(() => o.horizontal = false),
                ),
                Opcion(
                  texto: 'Horizontal',
                  grande: false,
                  activa: o.horizontal,
                  onTap: () => setState(() => o.horizontal = true),
                ),
              ]),
              _fila('TAMAÑO', [
                Opcion(
                  texto: 'Ajustar al papel',
                  grande: false,
                  activa: o.ajustarAncho,
                  onTap: () => setState(() => o.ajustarAncho = true),
                ),
                Opcion(
                  texto: 'Tamaño real',
                  grande: false,
                  activa: !o.ajustarAncho,
                  onTap: () => setState(() => o.ajustarAncho = false),
                ),
              ]),
              _fila('MÁRGENES BLANCOS', [
                Opcion(
                  texto: 'Quitar',
                  grande: false,
                  activa: o.recortarMargenes,
                  onTap: () => setState(() => o.recortarMargenes = true),
                ),
                Opcion(
                  texto: 'Mantener',
                  grande: false,
                  activa: !o.recortarMargenes,
                  onTap: () => setState(() => o.recortarMargenes = false),
                ),
              ]),
              Text(
                'OSCURIDAD: ${o.densidad > 0 ? '+' : ''}${o.densidad}',
                style: estiloTitular(14),
              ),
              Slider(
                value: o.densidad.toDouble(),
                min: -5,
                max: 5,
                divisions: 10,
                activeColor: tinta,
                inactiveColor: gris,
                label: '${o.densidad}',
                onChanged: (v) => setState(() => o.densidad = v.round()),
              ),
              const Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  Text('Más claro', style: TextStyle(fontSize: 14)),
                  Text('Más oscuro', style: TextStyle(fontSize: 14)),
                ],
              ),
              const SizedBox(height: 24),
              Row(
                children: [
                  Expanded(
                    child: Boton(
                      texto: 'RESTABLECER',
                      icono: Icons.restart_alt,
                      onTap: _restablecer,
                    ),
                  ),
                  const SizedBox(width: 14),
                  Expanded(
                    child: Boton(
                      texto: 'LISTO',
                      icono: Icons.check,
                      principal: true,
                      onTap: () {
                        _aplicarRango();
                        Navigator.pop(context);
                      },
                    ),
                  ),
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }
}
