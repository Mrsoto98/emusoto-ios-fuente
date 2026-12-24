#!/bin/bash
# Descarga un núcleo libretro para iOS (un .dylib dentro de un .zip), comprueba su huella
# y lo envuelve en un .framework para poder firmarlo dentro de la app.
# Uso: envolver_nucleo.sh <nombre> <url o ruta del .zip> <sha256> <version> [iOS mínimo]   (deja Vendor/<nombre>.framework)
set -e
NOMBRE="$1"; URL="$2"; SHA="$3"; VERSION="$4"; MINIMO="${5:-14.0}"
RAIZ="$PWD"
TMP="$RAIZ/_descargas/$NOMBRE"
rm -rf "$TMP"; mkdir -p "$TMP"
# Puede ser una dirección web o un .zip guardado en el proyecto (carpeta nucleos)
if [ -f "$URL" ]; then cp "$URL" "$TMP/nucleo.zip"; else curl -fsSL -o "$TMP/nucleo.zip" "$URL"; fi
echo "$SHA  $TMP/nucleo.zip" | shasum -a 256 -c -
unzip -q "$TMP/nucleo.zip" -d "$TMP/x"
DYLIB=$(find "$TMP/x" -type f -name "*.dylib" | head -1)
if [ -z "$DYLIB" ]; then echo "No hay .dylib en el zip de $NOMBRE"; exit 1; fi
FW="$RAIZ/Vendor/$NOMBRE.framework"
rm -rf "$FW"; mkdir -p "$FW"
cp "$DYLIB" "$FW/$NOMBRE"
# La licencia del núcleo viaja con él (GPL)
find "$TMP/x" -iname "*LICENSE*" -exec cp {} "$FW/" \; || true
codesign --remove-signature "$FW/$NOMBRE" || true
install_name_tool -id "@rpath/$NOMBRE.framework/$NOMBRE" "$FW/$NOMBRE"
cat > "$FW/Info.plist" <<PLIST
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
  <key>CFBundleDevelopmentRegion</key><string>en</string>
  <key>CFBundleExecutable</key><string>$NOMBRE</string>
  <key>CFBundleIdentifier</key><string>es.emesoto.emusoto.$(echo "$NOMBRE" | tr '_' '-')</string>
  <key>CFBundleInfoDictionaryVersion</key><string>6.0</string>
  <key>CFBundleName</key><string>$NOMBRE</string>
  <key>CFBundlePackageType</key><string>FMWK</string>
  <key>CFBundleShortVersionString</key><string>$VERSION</string>
  <key>CFBundleVersion</key><string>1</string>
  <key>CFBundleSupportedPlatforms</key><array><string>iPhoneOS</string></array>
  <key>MinimumOSVersion</key><string>$MINIMO</string>
</dict>
</plist>
PLIST
plutil -lint "$FW/Info.plist"
lipo -info "$FW/$NOMBRE"
# Apple rechaza la app entera si un motor no está como lo pide
python3 "$RAIZ/scripts/comprobar_motor.py" "$FW/$NOMBRE"
otool -L "$FW/$NOMBRE"
otool -l "$FW/$NOMBRE" | grep -A4 "LC_BUILD_VERSION\|LC_VERSION_MIN" || true
