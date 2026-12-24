# emusoto: Emulador (iPhone)

Código fuente de la app de iPhone [emusoto: Emulador](https://emesoto.es/emusoto/). Es software libre con licencia **GPL-3.0** ([LICENSE](LICENSE)).

emusoto abre copias de tus propios juegos y juegos homebrew de Game Boy, Game Boy Advance, DS, 3DS y PSP. No incluye juegos ni archivos de las consolas. No tiene relación con Nintendo ni con Sony.

## Qué hay

- `Arcilla/`: la app, en Swift, C y Objective-C.
- `parches/`: los cambios hechos a los motores de 3DS (Azahar) y DS (melonDS). Están explicados en `parches/LEEME.md`.
- `scripts/`: los que bajan y compilan los motores y preparan el proyecto.
- `nucleos/`: los motores de Game Boy/GBA y PSP, ya compilados.
- `project.yml` y `codemagic.yaml`: el proyecto de Xcode y los pasos exactos para compilarlo.

Algunas carcasas de la app no están aquí. Son solo dibujos: el código es el mismo y la app funciona sin ellas.

## Compilar

Hace falta un Mac con Xcode, Python 3, CMake y [XcodeGen](https://github.com/yonaskolb/XcodeGen). El flujo `ios-comprobar` de `codemagic.yaml` lleva todos los pasos, sin firma y sin claves de Apple. Para instalarla en un iPhone, usa tu propio identificador de app y tu firma.

## Motores y bibliotecas

| Programa | Uso | Licencia | Código |
|---|---|---|---|
| Azahar 2127.1.1 | 3DS | GPL-2.0 o posterior | https://github.com/azahar-emu/azahar |
| melonDS DS 1.4.0 | DS | GPL-3.0 | https://github.com/JesseTG/melonds-ds |
| melonDS | DS | GPL-3.0 | https://github.com/melonDS-emu/melonDS |
| mGBA (libretro) | Game Boy y GBA | MPL-2.0 | https://github.com/libretro/mgba (commit `0756cfb071bf1031b60777cfa02efa360a015c32`) |
| PPSSPP | PSP | GPL-2.0 o posterior | https://github.com/hrydgard/ppsspp |
| MoltenVK 1.4.2 | Imagen de 3DS y PSP | Apache-2.0 | https://github.com/KhronosGroup/MoltenVK |
| rcheevos | RetroAchievements | MIT | https://github.com/RetroAchievements/rcheevos |
| Bergamot | Traductor | MPL-2.0 | https://github.com/browsermt/bergamot-translator |
| ZIPFoundation | Abrir .zip | MIT | https://github.com/weichsel/ZIPFoundation |
| LZMA SDK | Abrir .7z | Dominio público | https://github.com/ip7z/7zip |
| Pixelify Sans | Letra | OFL-1.1 | https://github.com/eifetx/Pixelify-Sans |

mGBA y PPSSPP van sin cambios, tal como los compila [libretro](https://buildbot.libretro.com/nightly/apple/ios-arm64/latest/).

El nombre «emusoto», su icono y su mascota identifican a la app original. Si publicas tu propia versión, usa otros.

Contacto: emesoto.studios@gmail.com
