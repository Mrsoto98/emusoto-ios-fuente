// Cómo se amplían las imágenes de las consolas con pocos píxeles (DS, GBA y Game Boy).
#pragma once
#include <stddef.h>
#include <stdint.h>

#ifdef __cplusplus
extern "C" {
#endif

typedef enum {
    /// Píxeles tal cual
    EmuFiltroTipoNitido = 0,
    /// Bordes redondeados (Scale2x); luego la pantalla lo suaviza
    EmuFiltroTipoSuave = 1,
    /// Rejilla fina entre los píxeles, como en una pantalla de consola
    EmuFiltroTipoLCD = 2,
    /// Líneas horizontales, como en una tele antigua
    EmuFiltroTipoCRT = 3,
} EmuFiltroTipo;

/// Cuántas veces más grande sale la imagen con ese filtro (1, 2 o 3).
unsigned EmuFiltroEscala(EmuFiltroTipo tipo);

/// Amplía una imagen XRGB8888. `paso` y `pasoDestino` van en píxeles; el destino mide ancho*escala x alto*escala.
/// `franja` es el alto de cada pantalla (en la DS hay dos en la misma imagen): los bordes de una no se mezclan con la otra.
void EmuFiltroAplicar(EmuFiltroTipo tipo, const uint32_t *origen, unsigned ancho, unsigned alto, size_t paso,
                      unsigned franja, uint32_t *destino, size_t pasoDestino);

#ifdef __cplusplus
}
#endif
