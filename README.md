# CabPrint

App Android para imprimir albaranes en PDF desde el móvil en impresoras Brother **RJ-4030** y **RJ-4230B** por Bluetooth, sin PrinterShare.

## Uso

1. Emparejar la impresora con el móvil una vez (Ajustes → Bluetooth).
2. Abrir el PDF → **Compartir** → **Imprimir CTC**. Se imprime directamente.
3. También se puede abrir la app y pulsar **Elegir PDF e imprimir**.

## Funciones

- Lista de impresoras emparejadas con luz de estado (verde: en línea, amarilla: aviso, roja: sin conexión). Se elige tocando y la app la recuerda.
- Copias 1 o 2, botón Reimprimir el último y ticket de prueba (menú ☰).
- Los PDF se imprimen sin márgenes blancos para que el texto salga más grande.
- Reintento automático si falla el Bluetooth; batería de la impresora cuando la informa.
- Menú ☰ con Instrucciones, Privacidad y código libre, y Acerca de.

## Privacidad

Sin permiso de Internet, sin cuentas, sin estadísticas. Los documentos solo viajan por Bluetooth del móvil a la impresora. Solo se guarda en el móvil la impresora elegida, las copias y el último documento (para reimprimirlo).

## Licencia

MIT. Usa el SDK de Brother (propiedad de Brother Industries) mediante `another_brother` (BSD).

## Descargar el APK

Pestaña **Releases** del repositorio → última versión → `imprimir-ctc.apk`.

## Cómo se compila

GitHub Actions (`.github/workflows/build.yml`) genera el proyecto Android con `flutter create`, lo ajusta con `tool/configurar_android.py` (permisos, menú Compartir, reglas R8) y compila el APK en cada push a `main`.

Usa `another_brother` 2.2.4, que envuelve el SDK oficial Brother Print SDK para Android.
