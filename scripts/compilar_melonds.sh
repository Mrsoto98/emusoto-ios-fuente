#!/bin/bash
# Compila el motor de DS (melonDS DS) para iPhone con el parche del 3D en HD (parches/LEEME.md).
# Si ya está en la caché con los mismos parches y las mismas opciones, usa ese.
# Uso: compilar_melonds.sh <carpeta de la caché>   (deja <carpeta de la caché>/melondsds_libretro.zip y su huella en .sha256)
set -eo pipefail
VERSION="1.4.0"
COMMIT="f394adbacb5722ee97c1b37c8064da9a25818310"
# melonDS DS $VERSION usa una rama de este repositorio. Va fijada: así un cambio en la rama no cambia el motor
COMMIT_MELONDS="16f127dbb587a73371827ce79689c5d237c4b59b"
RAIZ="$PWD"
PARCHE="$RAIZ/parches/melonds-ds-$VERSION-hd.patch"
PARCHE_MELONDS="$RAIZ/parches/melonDS-hd.patch"
CACHE="$1"
[ -n "$CACHE" ] || { echo "Falta la carpeta de la caché"; exit 1; }
for P in "$PARCHE" "$PARCHE_MELONDS"; do [ -f "$P" ] || { echo "Falta $P"; exit 1; }; done
mkdir -p "$CACHE"
ZIP="$CACHE/melondsds_libretro.zip"
HUELLA=$(cat "$PARCHE" "$PARCHE_MELONDS" "$RAIZ/scripts/compilar_melonds.sh" | shasum -a 256 | cut -d' ' -f1)

if [ -f "$ZIP" ] && [ "$(cat "$CACHE/huella" 2>/dev/null)" = "$HUELLA" ]; then
  echo "Motor de DS: ya compilado, se usa el de la caché"
  exit 0
fi
rm -f "$ZIP" "$ZIP.sha256" "$CACHE/huella"

# Siempre las herramientas de Xcode, aunque el Mac traiga otras con el mismo nombre o ajustes que las cambien
unset SDKROOT LDFLAGS CFLAGS LD_NO_ENCRYPT
export CC=/usr/bin/clang CXX=/usr/bin/clang++
export CXXFLAGS="-Wno-deprecated-declarations -Wno-unknown-attributes"
SDK=$(xcrun --sdk iphoneos --show-sdk-path)

# Apple rechaza (error 90125) los motores sin LC_ENCRYPTION_INFO: se mira primero con una biblioteca de una línea
MUESTRA="$RAIZ/_descargas/muestra-ds"
rm -rf "$MUESTRA"; mkdir -p "$MUESTRA"
echo 'int muestra(void) { return 1; }' > "$MUESTRA/m.c"
probar() {
  "$CC" -arch arm64 -isysroot "$SDK" -miphoneos-version-min=14.0 -dynamiclib "$@" -o "$MUESTRA/m.dylib" "$MUESTRA/m.c" \
    && python3 "$RAIZ/scripts/comprobar_motor.py" "$MUESTRA/m.dylib"
}
ENLACE=""
if probar -Wl,-encryptable; then ENLACE="-Wl,-encryptable"
elif ! probar; then echo "El enlazador no deja las bibliotecas como las pide Apple"; xcrun ld -v; exit 1; fi

FUENTE="$RAIZ/_descargas/melonds-ds-fuente"
NUCLEO="$RAIZ/_descargas/melonDS-fuente"
rm -rf "$FUENTE" "$NUCLEO"
bajar() { # <carpeta> <dirección> <commit>
  git init --quiet "$1"
  git -C "$1" fetch --quiet --depth 1 "$2" "$3"
  git -C "$1" checkout --quiet FETCH_HEAD
  [ "$(git -C "$1" rev-parse HEAD)" = "$3" ] || { echo "$2 no ha dado la versión $3"; exit 1; }
}
bajar "$FUENTE" https://github.com/JesseTG/melonds-ds "$COMMIT"
bajar "$NUCLEO" https://github.com/JesseTG/melonDS "$COMMIT_MELONDS"
git -C "$FUENTE" apply "$PARCHE"
git -C "$NUCLEO" apply "$PARCHE_MELONDS"

command -v cmake >/dev/null || brew install cmake
cd "$FUENTE"
# Las opciones de .gitlab-ci.yml de melonDS DS (libretro-build-ios-arm64). Sin OpenGL, que en iPhone está retirado, y sin JIT
cmake -B build -DCMAKE_BUILD_TYPE=Release --toolchain ./cmake/toolchain/ios.toolchain.cmake -DPLATFORM=OS64 \
  -DDEPLOYMENT_TARGET=14.0 -DBUILD_AS_SHARED_LIBRARY=ON -DENABLE_OPENGL=OFF -DENABLE_JIT=OFF -Wno-deprecated \
  -DCMAKE_SHARED_LINKER_FLAGS="$ENLACE" -DFETCHCONTENT_SOURCE_DIR_MELONDS="$NUCLEO" . > /tmp/melonds.log 2>&1 \
  || { tail -60 /tmp/melonds.log; exit 1; }
cmake --build build --target melondsds_libretro --config Release --parallel "$(sysctl -n hw.ncpu)" >> /tmp/melonds.log 2>&1 \
  || { grep -n -A6 "error:" /tmp/melonds.log | head -60; tail -40 /tmp/melonds.log; exit 1; }

HECHO=$(find build -type f -name "melondsds_libretro*.dylib" | head -1)
[ -n "$HECHO" ] || { echo "melonDS DS no ha dejado ningún .dylib"; find build -name "melondsds*"; exit 1; }
python3 "$RAIZ/scripts/comprobar_motor.py" "$HECHO" || { otool -l "$HECHO" | head -120; exit 1; }
# Sin los símbolos internos pesa menos. Si al quitarlos se estropea, se queda como estaba
cp "$HECHO" "$HECHO.entero"
xcrun strip -x "$HECHO"
python3 "$RAIZ/scripts/comprobar_motor.py" "$HECHO" || mv "$HECHO.entero" "$HECHO"
for F in init run load_game set_environment; do
  nm -gU "$HECHO" | grep "_retro_$F$" >/dev/null || { echo "Al motor de DS le falta retro_$F"; exit 1; }
done
grep -q melonds_software_resolution "$HECHO" || { echo "El motor de DS ha salido sin el 3D en HD"; exit 1; }

# Como lo espera envolver_nucleo.sh: un .zip con el .dylib y su licencia
mkdir -p "$FUENTE/zip"
cp "$HECHO" "$FUENTE/zip/melondsds_libretro_ios.dylib"
cp "$FUENTE/LICENSE" "$FUENTE/zip/LICENSE"
(cd "$FUENTE/zip" && zip -q -r "$ZIP" .)
shasum -a 256 "$ZIP" | cut -d' ' -f1 > "$ZIP.sha256"
echo "$HUELLA" > "$CACHE/huella"
cd "$RAIZ"
rm -rf "$FUENTE" "$NUCLEO"
ls -l "$ZIP"
