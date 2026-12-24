#include "EmuGzip.h"

#include <stdio.h>
#include <stdlib.h>
#include <zlib.h>

bool EmuGzipDescomprimir(const char *origen, const char *destino) {
    enum { TROZO = 64 * 1024 };
    gzFile entrada = gzopen(origen, "rb");
    if (!entrada) return false;
    FILE *salida = fopen(destino, "wb");
    char *trozo = malloc(TROZO);
    bool bien = salida && trozo;
    while (bien) {
        int leidos = gzread(entrada, trozo, TROZO);
        if (leidos < 0) bien = false;
        if (leidos <= 0) break;
        if (fwrite(trozo, 1, (size_t)leidos, salida) != (size_t)leidos) bien = false;
    }
    free(trozo);
    // Un archivo cortado a la mitad solo se nota al cerrarlo
    if (gzclose(entrada) != Z_OK) bien = false;
    if (salida && fclose(salida) != 0) bien = false;
    return bien;
}
