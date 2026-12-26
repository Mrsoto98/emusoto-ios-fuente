// Cómo se amplían las imágenes de las consolas con pocos píxeles (DS, GBA y Game Boy).
#pragma once
#include <stddef.h>
#include <stdint.h>

#ifdef __cplusplus
extern "C" {
#endif

typedef enum {
    /// La imagen de la consola sin tocar
    EmuFiltroTipoOriginal = 0,
    /// Bordes redondeados (Scale2x); luego la pantalla lo suaviza
    EmuFiltroTipoSuave = 1,
    /// Rejilla fina entre los píxeles, como en una pantalla de consola
    EmuFiltroTipoLCD = 2,
    /// Líneas horizontales, como en una tele antigua
    EmuFiltroTipoCRT = 3,
    /// Solo en la DS: `EmuFiltroDibujosDS`, que va aparte
    EmuFiltroTipoDibujos = 4,
} EmuFiltroTipo;

/// Cuántas veces más grande sale la imagen con ese filtro (1, 2 o 3).
unsigned EmuFiltroEscala(EmuFiltroTipo tipo);

/// Amplía una imagen XRGB8888. `paso` y `pasoDestino` van en píxeles; el destino mide ancho*escala x alto*escala.
/// `franja` es el alto de cada pantalla (en la DS hay dos en la misma imagen): los bordes de una no se mezclan con la otra.
void EmuFiltroAplicar(EmuFiltroTipo tipo, const uint32_t *origen, unsigned ancho, unsigned alto, size_t paso,
                      unsigned franja, uint32_t *destino, size_t pasoDestino);

/// «Mejorar los dibujos» en la DS: redibuja el 2D de una pantalla (0, la de arriba; 1, la de abajo) sin escalones de píxel.
/// Es el filtro HdShader de Android. `origen` son las dos pantallas, una encima de otra: 256x384 por `escala`, la del 3D en HD, de
/// 1 a 4. Los píxeles de la DS en los que hay 3D con más resolución se quedan como están. `destino` mide 256x384 por
/// `escalaDestino`, que es un múltiplo de `escala` y como mucho 4. Las dos pantallas se pueden hacer a la vez, pero no la misma.
void EmuFiltroDibujosDS(unsigned pantalla, const uint32_t *origen, unsigned escala, size_t paso, uint32_t *destino,
                        unsigned escalaDestino, size_t pasoDestino);

#ifdef __cplusplus
}
#endif
