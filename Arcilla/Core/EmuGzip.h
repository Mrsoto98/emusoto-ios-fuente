// Descomprime los archivos .gz del diccionario del traductor.
#pragma once
#include <stdbool.h>

#ifdef __cplusplus
extern "C" {
#endif

/// Deja en `destino` el contenido de `origen`. Si `origen` no va comprimido, lo copia tal cual.
bool EmuGzipDescomprimir(const char *origen, const char *destino);

#ifdef __cplusplus
}
#endif
