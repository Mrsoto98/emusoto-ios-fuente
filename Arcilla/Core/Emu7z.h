// Saca los juegos de un .7z.
#pragma once
#include <stdbool.h>
#include <stdint.h>

#ifdef __cplusplus
extern "C" {
#endif

typedef enum {
    Emu7zBien = 0,
    /// No es un .7z, está roto o lleva contraseña
    Emu7zNoVale,
    /// Comprimido con un método que casi nadie usa
    Emu7zMetodo,
    Emu7zMemoria,
    /// No se pudo escribir: lo normal es que no quede sitio
    Emu7zSitio,
} Emu7zResultado;

/// Si el archivo es un .7z por dentro, se llame como se llame.
bool Emu7zEs(const char *archivo);

/// Deja en `carpeta` los archivos que `interesa` acepte, con sus subcarpetas. Va escribiendo según lee: la memoria que usa no depende de
/// lo grande que sea el juego.
Emu7zResultado Emu7zSacar(const char *archivo, const char *carpeta, void *contexto,
                          bool (*interesa)(void *contexto, const char *nombre),
                          void (*avance)(void *contexto, uint64_t hecho, uint64_t total));

#ifdef __cplusplus
}
#endif
