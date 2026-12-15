import 'package:flutter/material.dart';

/// Neobrutalismo sobrio: negro sobre claro, bordes gruesos, sombras duras.
/// El color se reserva para el semáforo y el resultado.
const fondo = Color(0xFFF4F2EC);
const tinta = Color(0xFF111111);
const blanco = Colors.white;
const verde = Color(0xFF1FA34A);
const ambar = Color(0xFFF2B705);
const rojo = Color(0xFFD7263D);
const gris = Color(0xFF9E9E9E);

const titular = 'ArchivoBlack';

ThemeData temaCabPrint() {
  final base = ColorScheme.fromSeed(seedColor: tinta).copyWith(
    primary: tinta,
    onPrimary: blanco,
    surface: fondo,
    onSurface: tinta,
  );
  return ThemeData(
    useMaterial3: true,
    colorScheme: base,
    fontFamily: 'SpaceGrotesk',
    scaffoldBackgroundColor: fondo,
    appBarTheme: const AppBarTheme(
      backgroundColor: fondo,
      foregroundColor: tinta,
      elevation: 0,
      scrolledUnderElevation: 0,
      centerTitle: false,
    ),
    drawerTheme: const DrawerThemeData(
      backgroundColor: fondo,
      shape: RoundedRectangleBorder(),
    ),
    progressIndicatorTheme: const ProgressIndicatorThemeData(color: tinta),
  );
}

TextStyle estiloTitular(double size, {Color color = tinta}) => TextStyle(
      fontFamily: titular,
      fontSize: size,
      color: color,
      height: 1.1,
    );

/// Caja con borde negro y sombra dura. Si tiene [onTap], se "hunde" al pulsar.
class Bloque extends StatefulWidget {
  const Bloque({
    super.key,
    required this.child,
    this.color = blanco,
    this.onTap,
    this.sombra = 6,
    this.padding = const EdgeInsets.all(16),
    this.etiqueta,
  });

  final Widget child;
  final Color color;
  final VoidCallback? onTap;
  final double sombra;
  final EdgeInsets padding;
  final String? etiqueta; // texto para lectores de pantalla

  @override
  State<Bloque> createState() => _BloqueState();
}

class _BloqueState extends State<Bloque> {
  bool _pulsado = false;

  void _pulsar(bool v) {
    if (widget.onTap != null) setState(() => _pulsado = v);
  }

  @override
  Widget build(BuildContext context) {
    final hundido = _pulsado ? widget.sombra : 0.0;
    final caja = AnimatedContainer(
      duration: const Duration(milliseconds: 70),
      transform: Matrix4.translationValues(hundido, hundido, 0),
      padding: widget.padding,
      decoration: BoxDecoration(
        color: widget.color,
        border: Border.all(color: tinta, width: 3),
        boxShadow: [
          BoxShadow(
            color: tinta,
            offset: Offset(widget.sombra - hundido, widget.sombra - hundido),
          ),
        ],
      ),
      child: widget.child,
    );
    return Semantics(
      button: widget.onTap != null,
      label: widget.etiqueta,
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTapDown: (_) => _pulsar(true),
        onTapUp: (_) => _pulsar(false),
        onTapCancel: () => _pulsar(false),
        onTap: widget.onTap,
        child: caja,
      ),
    );
  }
}

/// Botón grande. [principal] = negro; si no, blanco. Sin [onTap] se ve apagado.
class Boton extends StatelessWidget {
  const Boton({
    super.key,
    required this.texto,
    required this.icono,
    this.onTap,
    this.principal = false,
  });

  final String texto;
  final IconData icono;
  final VoidCallback? onTap;
  final bool principal;

  @override
  Widget build(BuildContext context) {
    final fg = principal ? blanco : tinta;
    return Opacity(
      opacity: onTap == null ? 0.4 : 1,
      child: Bloque(
        color: principal ? tinta : blanco,
        onTap: onTap,
        etiqueta: texto,
        padding: EdgeInsets.symmetric(
          horizontal: 16,
          vertical: principal ? 20 : 14,
        ),
        child: Row(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            Icon(icono, color: fg, size: principal ? 26 : 22),
            const SizedBox(width: 12),
            Flexible(
              child: principal
                  ? FittedBox(
                      fit: BoxFit.scaleDown,
                      child: Text(texto, style: estiloTitular(19, color: fg)),
                    )
                  : Text(
                      texto,
                      overflow: TextOverflow.ellipsis,
                      style: estiloTitular(15, color: fg),
                    ),
            ),
          ],
        ),
      ),
    );
  }
}

/// Logo en línea para la barra superior: [CAB][PRINT].
class LogoLinea extends StatelessWidget {
  const LogoLinea({super.key, this.alto = 30});

  final double alto;

  @override
  Widget build(BuildContext context) {
    final s = alto * 0.62;
    return Semantics(
      label: 'CabPrint',
      child: ExcludeSemantics(
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Container(
              height: alto,
              alignment: Alignment.center,
              padding: EdgeInsets.symmetric(horizontal: alto * 0.25),
              color: tinta,
              child: Text('CAB', style: estiloTitular(s, color: blanco)),
            ),
            Container(
              height: alto,
              alignment: Alignment.center,
              padding: EdgeInsets.symmetric(horizontal: alto * 0.22),
              decoration: BoxDecoration(
                color: blanco,
                border: Border.all(color: tinta, width: 3),
              ),
              child: Text('PRINT', style: estiloTitular(s)),
            ),
          ],
        ),
      ),
    );
  }
}

/// Logo grande (opción 5): CAB en bloque negro y PRINT como ticket rasgado.
class LogoBloques extends StatelessWidget {
  const LogoBloques({super.key, this.escala = 1});

  final double escala;

  @override
  Widget build(BuildContext context) {
    final e = escala;
    return Semantics(
      label: 'CabPrint',
      child: ExcludeSemantics(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          mainAxisSize: MainAxisSize.min,
          children: [
            Container(
              color: tinta,
              padding: EdgeInsets.fromLTRB(14 * e, 8 * e, 14 * e, 6 * e),
              child: Text('CAB', style: estiloTitular(48 * e, color: blanco)),
            ),
            Padding(
              padding: EdgeInsets.only(left: 18 * e),
              child: CustomPaint(
                painter: _Ticket(grosor: 3.5 * e, diente: 7 * e),
                child: Padding(
                  padding: EdgeInsets.fromLTRB(14 * e, 8 * e, 14 * e, 18 * e),
                  child: Text('PRINT', style: estiloTitular(40 * e)),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _Ticket extends CustomPainter {
  _Ticket({required this.grosor, required this.diente});

  final double grosor;
  final double diente;

  @override
  void paint(Canvas canvas, Size size) {
    final w = size.width, h = size.height;
    final n = (w / (diente * 2)).floor().clamp(4, 40);
    final paso = w / n;
    final p = Path()
      ..moveTo(0, 0)
      ..lineTo(w, 0)
      ..lineTo(w, h);
    for (var i = 1; i <= n; i++) {
      p.lineTo(w - paso * i, i.isOdd ? h - diente : h);
    }
    p.close();
    canvas.drawPath(p, Paint()..color = blanco);
    canvas.drawPath(
      p,
      Paint()
        ..color = tinta
        ..style = PaintingStyle.stroke
        ..strokeWidth = grosor
        ..strokeJoin = StrokeJoin.miter,
    );
  }

  @override
  bool shouldRepaint(covariant _Ticket old) =>
      old.grosor != grosor || old.diente != diente;
}
