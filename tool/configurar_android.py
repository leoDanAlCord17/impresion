"""Ajusta el proyecto Android generado por `flutter create`.

- Nombre visible de la app.
- Permisos de Bluetooth.
- Aparecer en el menú "Compartir" de Android para PDF e imágenes.
- Reglas de R8 para no eliminar el SDK de Brother en la versión release.
"""
import pathlib
import re

app = pathlib.Path("android/app")
manifest = app / "src/main/AndroidManifest.xml"
xml = manifest.read_text(encoding="utf-8")

permisos = """
    <uses-permission android:name="android.permission.BLUETOOTH" android:maxSdkVersion="30" />
    <uses-permission android:name="android.permission.BLUETOOTH_ADMIN" android:maxSdkVersion="30" />
    <uses-permission android:name="android.permission.BLUETOOTH_CONNECT" />
    <uses-permission android:name="android.permission.BLUETOOTH_SCAN" android:usesPermissionFlags="neverForLocation" />
"""
# Quita permisos que añade el plugin de Brother y que la app no usa:
# sin Internet nada puede salir del móvil.
quitar = """
    <uses-permission android:name="android.permission.INTERNET" tools:node="remove" />
    <uses-permission android:name="android.permission.ACCESS_COARSE_LOCATION" tools:node="remove" />
    <!-- Solo Android 11 o anterior: Android exige ubicación para buscar
         dispositivos Bluetooth cercanos (vincular una impresora). -->
    <uses-permission android:name="android.permission.ACCESS_FINE_LOCATION" android:maxSdkVersion="30" tools:node="replace" />
    <uses-permission android:name="android.permission.WRITE_EXTERNAL_STORAGE" tools:node="remove" />
"""
if "BLUETOOTH_CONNECT" not in xml:
    xml = xml.replace("<application", permisos + quitar + "    <application", 1)
if "xmlns:tools" not in xml:
    xml = xml.replace("<manifest ", '<manifest xmlns:tools="http://schemas.android.com/tools" ', 1)

xml = re.sub(r'android:label="[^"]*"', 'android:label="CabPrint"', xml, count=1)
xml = xml.replace('android:launchMode="singleTop"', 'android:launchMode="singleTask"')

filtros = """
            <intent-filter>
                <action android:name="android.intent.action.SEND" />
                <category android:name="android.intent.category.DEFAULT" />
                <data android:mimeType="application/pdf" />
            </intent-filter>
            <intent-filter>
                <action android:name="android.intent.action.SEND" />
                <category android:name="android.intent.category.DEFAULT" />
                <data android:mimeType="image/*" />
            </intent-filter>
            <!-- "Abrir con…": así CabPrint aparece en apps que abren el PDF
                 directamente (y se puede marcar "Siempre"). -->
            <intent-filter>
                <action android:name="android.intent.action.VIEW" />
                <category android:name="android.intent.category.DEFAULT" />
                <data android:scheme="content" android:mimeType="application/pdf" />
            </intent-filter>
            <intent-filter>
                <action android:name="android.intent.action.VIEW" />
                <category android:name="android.intent.category.DEFAULT" />
                <data android:scheme="file" android:mimeType="application/pdf" />
            </intent-filter>
        </activity>"""
if "android.intent.action.SEND" not in xml:
    xml = xml.replace("</activity>", filtros, 1)

manifest.write_text(xml, encoding="utf-8")

# receive_sharing_intent exige compilar contra Android SDK 37.
gradle = app / "build.gradle.kts"
kts = gradle.read_text(encoding="utf-8")
kts = re.sub(r"compileSdk = [^\n]+", "compileSdk = 37", kts, count=1)
gradle.write_text(kts, encoding="utf-8")

# Algunos plugins antiguos (file_picker, another_brother) compilan contra
# SDK 34 y fallan con dependencias que exigen 36+. Se fuerza 37 en todos.
raiz = pathlib.Path("android/build.gradle.kts")
forzar = """subprojects {
    afterEvaluate {
        val ext = extensions.findByName("android") ?: return@afterEvaluate
        runCatching {
            ext.javaClass.getMethod("setCompileSdk", Integer::class.java).invoke(ext, 37)
        }.recoverCatching {
            ext.javaClass.getMethod("compileSdkVersion", Int::class.javaPrimitiveType).invoke(ext, 37)
        }
    }
}

"""
texto = raiz.read_text(encoding="utf-8")
if "setCompileSdk" not in texto:
    raiz.write_text(forzar + texto, encoding="utf-8")

(app / "proguard-rules.pro").write_text(
    "-keep class com.brother.** { *; }\n"
    "-keep class com.rouninlabs.** { *; }\n"
    "-dontwarn com.brother.**\n",
    encoding="utf-8",
)

# Icono de la app (logo opción 5). Se quita el icono adaptativo de Flutter
# (mipmap-anydpi-*), que en Android 8+ tiene prioridad sobre los PNG.
import shutil
for d in (app / "src/main/res").glob("mipmap-anydpi*"):
    shutil.rmtree(d)
for d in ["mdpi", "hdpi", "xhdpi", "xxhdpi", "xxxhdpi"]:
    destino = app / f"src/main/res/mipmap-{d}"
    destino.mkdir(parents=True, exist_ok=True)
    shutil.copy(f"tool/icono/ic_launcher-{d}.png", destino / "ic_launcher.png")

# Código nativo para buscar y vincular impresoras desde la app.
kt = next((app / "src/main/kotlin").rglob("MainActivity.kt"))
kt.write_text(pathlib.Path("tool/android/MainActivity.kt").read_text(encoding="utf-8"), encoding="utf-8")

# Firma fija: misma clave en todas las versiones, para actualizar sin desinstalar.
kts = gradle.read_text(encoding="utf-8")
if 'create("cabprint")' not in kts:
    kts = kts.replace("    buildTypes {", """    signingConfigs {
        create("cabprint") {
            storeFile = file(System.getenv("CABPRINT_KEYSTORE") ?: "cabprint.jks")
            storePassword = System.getenv("CABPRINT_CLAVE")
            keyAlias = "cabprint"
            keyPassword = System.getenv("CABPRINT_CLAVE")
        }
    }

    buildTypes {""", 1)
    # Sin la clave (secreto sin configurar) compila igual, pero el workflow
    # no publica ese APK.
    kts = kts.replace('signingConfig = signingConfigs.getByName("debug")',
                      'signingConfig = if (System.getenv("CABPRINT_CLAVE").isNullOrEmpty()) '
                      'signingConfigs.getByName("debug") else signingConfigs.getByName("cabprint")')
    assert 'getByName("cabprint")' in kts, "No se pudo configurar la firma"
    gradle.write_text(kts, encoding="utf-8")

print(xml)
