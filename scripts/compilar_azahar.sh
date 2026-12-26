#!/bin/bash
# Compila el motor de 3DS (Azahar) para iPhone con nuestros parches (parches/LEEME.md).
# Si ya está en la caché con los mismos parches y las mismas opciones, usa ese.
# Uso: compilar_azahar.sh <carpeta de la caché>   (deja <carpeta de la caché>/azahar_libretro.dylib)
set -eo pipefail
VERSION="2127.1.1"
COMMIT="5f885223e336d9059835cc37255a3999f7dcb042"
RAIZ="$PWD"
PARCHES=()
for NOMBRE in salas paradas reloj trucos guardar partidas camara; do PARCHES+=("$RAIZ/parches/azahar-$VERSION-$NOMBRE.patch"); done
FUNCIONES=(room_create room_join room_leave room_members clock_sync camera_image)
CACHE="$1"
[ -n "$CACHE" ] || { echo "Falta la carpeta de la caché"; exit 1; }
for PARCHE in "${PARCHES[@]}"; do [ -f "$PARCHE" ] || { echo "Falta $PARCHE"; exit 1; }; done
mkdir -p "$CACHE"
DYLIB="$CACHE/azahar_libretro.dylib"
HUELLA=$(cat "${PARCHES[@]}" "$RAIZ/scripts/compilar_azahar.sh" | shasum -a 256 | cut -d' ' -f1)

if [ -f "$DYLIB" ] && [ "$(cat "$CACHE/huella" 2>/dev/null)" = "$HUELLA" ]; then
  echo "Motor de 3DS: ya compilado, se usa el de la caché"
  exit 0
fi
rm -f "$DYLIB" "$CACHE/huella"

# Siempre las herramientas de Xcode, aunque el Mac traiga otras con el mismo nombre o ajustes que las cambien
unset SDKROOT LDFLAGS CFLAGS CXXFLAGS LD_NO_ENCRYPT
export CC=/usr/bin/clang CXX=/usr/bin/clang++
SDK=$(xcrun --sdk iphoneos --show-sdk-path)

# Apple rechaza (error 90125) los motores sin LC_ENCRYPTION_INFO. Se mira primero con una biblioteca de una línea,
# para no enterarse después de compilar Azahar entero.
MUESTRA="$RAIZ/_descargas/muestra"
rm -rf "$MUESTRA"; mkdir -p "$MUESTRA"
echo 'int muestra(void) { return 1; }' > "$MUESTRA/m.c"
probar() {
  "$CC" -arch arm64 -isysroot "$SDK" -miphoneos-version-min=14.0 -dynamiclib "$@" -o "$MUESTRA/m.dylib" "$MUESTRA/m.c" \
    && python3 "$RAIZ/scripts/comprobar_motor.py" "$MUESTRA/m.dylib"
}
ENLACE=""
if probar -Wl,-encryptable; then ENLACE="-Wl,-encryptable"
elif ! probar; then echo "El enlazador no deja las bibliotecas como las pide Apple"; xcrun ld -v; exit 1; fi

FUENTE="$RAIZ/_descargas/azahar-fuente"
rm -rf "$FUENTE"
git clone --quiet --depth 1 --branch "$VERSION" https://github.com/azahar-emu/azahar "$FUENTE"
cd "$FUENTE"
[ "$(git rev-parse HEAD)" = "$COMMIT" ] || { echo "La versión $VERSION de Azahar ya no es la misma"; exit 1; }
git submodule update --quiet --init --recursive --depth 1 --jobs 8
for PARCHE in "${PARCHES[@]}"; do git apply "$PARCHE"; done
# En iPhone solo se ven desde fuera las funciones de esta lista. Se mira ahora, y no después de compilarlo todo
for F in "${FUNCIONES[@]}"; do
  grep -qx "_emusoto_$F" src/citra_libretro/libretro.osx.def || { echo "Falta _emusoto_$F en libretro.osx.def (parches/)"; exit 1; }
done

command -v cmake >/dev/null || brew install cmake
# Las opciones de .github/workflows/libretro.yml de Azahar (libretro-ios)
cmake -DCMAKE_BUILD_TYPE=Release -DENABLE_LIBRETRO=ON -DCMAKE_POSITION_INDEPENDENT_CODE=ON \
  -DCMAKE_C_FLAGS=-DIOS -DCMAKE_CXX_FLAGS=-DIOS -DIOS=ON -DCMAKE_SYSTEM_NAME=iOS \
  -DCMAKE_OSX_SYSROOT="$SDK" -DCMAKE_SHARED_LINKER_FLAGS="$ENLACE" \
  -DCMAKE_OSX_DEPLOYMENT_TARGET=14.0 -DCMAKE_OSX_ARCHITECTURES=arm64 \
  -DCITRA_USE_PRECOMPILED_HEADERS=OFF -DENABLE_OPT=OFF . -B build > /tmp/azahar.log 2>&1 \
  || { tail -60 /tmp/azahar.log; exit 1; }
cmake --build build --target citra_libretro --config Release --parallel "$(sysctl -n hw.ncpu)" >> /tmp/azahar.log 2>&1 \
  || { grep -n -A6 "error:" /tmp/azahar.log | head -60; tail -40 /tmp/azahar.log; exit 1; }

HECHO=$(find build/bin -type f -name "azahar_libretro*.dylib" | head -1)
[ -n "$HECHO" ] || { echo "Azahar no ha dejado ningún .dylib"; find build/bin; exit 1; }
python3 "$RAIZ/scripts/comprobar_motor.py" "$HECHO" \
  || { otool -l "$HECHO" | head -120; find build -name link.txt -path "*citra_libretro*" -exec cat {} +; exit 1; }
# Sin los símbolos internos pesa menos. Si al quitarlos se estropea, se queda como estaba
cp "$HECHO" "$HECHO.entero"
xcrun strip -x "$HECHO"
python3 "$RAIZ/scripts/comprobar_motor.py" "$HECHO" || mv "$HECHO.entero" "$HECHO"
for F in "${FUNCIONES[@]}"; do
  nm -gU "$HECHO" | grep "_emusoto_$F$" >/dev/null || { echo "Al motor de 3DS le falta emusoto_$F"; exit 1; }
done
cp "$HECHO" "$DYLIB"
echo "$HUELLA" > "$CACHE/huella"
cd "$RAIZ"
rm -rf "$FUENTE"
ls -l "$DYLIB"
