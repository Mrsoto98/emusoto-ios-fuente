#include "EmuFiltros.h"

unsigned EmuFiltroEscala(EmuFiltroTipo tipo) {
    switch (tipo) {
    case EmuFiltroTipoSuave: return 2;
    case EmuFiltroTipoLCD:
    case EmuFiltroTipoCRT: return 3;
    default: return 1;
    }
}

/// Oscurece un color: `parte` va de 0 a 256.
static inline uint32_t oscurecer(uint32_t c, uint32_t parte) {
    uint32_t rb = ((c & 0x00FF00FFu) * parte >> 8) & 0x00FF00FFu;
    uint32_t g = ((c & 0x0000FF00u) * parte >> 8) & 0x0000FF00u;
    return rb | g;
}

static void suavizar(const uint32_t *origen, unsigned ancho, unsigned alto, size_t paso, unsigned franja,
                     uint32_t *destino, size_t pasoDestino) {
    for (unsigned y = 0; y < alto; y++) {
        const unsigned primera = y / franja * franja;
        const unsigned ultima = primera + franja - 1 < alto - 1 ? primera + franja - 1 : alto - 1;
        const uint32_t *fila = origen + y * paso;
        const uint32_t *arriba = y > primera ? fila - paso : fila;
        const uint32_t *abajo = y < ultima ? fila + paso : fila;
        uint32_t *d0 = destino + (size_t)y * 2 * pasoDestino;
        uint32_t *d1 = d0 + pasoDestino;
        for (unsigned x = 0; x < ancho; x++) {
            // El cuarto byte no se usa y cada motor pone algo distinto: fuera al comparar
            const uint32_t e = fila[x] & 0xFFFFFFu;
            const uint32_t b = arriba[x] & 0xFFFFFFu;
            const uint32_t h = abajo[x] & 0xFFFFFFu;
            const uint32_t d = (x > 0 ? fila[x - 1] : fila[x]) & 0xFFFFFFu;
            const uint32_t f = (x + 1 < ancho ? fila[x + 1] : fila[x]) & 0xFFFFFFu;
            if (b != h && d != f) {
                d0[x * 2] = d == b ? d : e;
                d0[x * 2 + 1] = b == f ? f : e;
                d1[x * 2] = d == h ? d : e;
                d1[x * 2 + 1] = h == f ? f : e;
            } else {
                d0[x * 2] = d0[x * 2 + 1] = d1[x * 2] = d1[x * 2 + 1] = e;
            }
        }
    }
}

static void rejilla(const uint32_t *origen, unsigned ancho, unsigned alto, size_t paso, uint32_t *destino,
                    size_t pasoDestino, const uint16_t parte[3][3]) {
    for (unsigned y = 0; y < alto; y++) {
        const uint32_t *fila = origen + y * paso;
        for (unsigned j = 0; j < 3; j++) {
            uint32_t *d = destino + ((size_t)y * 3 + j) * pasoDestino;
            for (unsigned x = 0; x < ancho; x++) {
                d[x * 3] = oscurecer(fila[x], parte[j][0]);
                d[x * 3 + 1] = oscurecer(fila[x], parte[j][1]);
                d[x * 3 + 2] = oscurecer(fila[x], parte[j][2]);
            }
        }
    }
}

void EmuFiltroAplicar(EmuFiltroTipo tipo, const uint32_t *origen, unsigned ancho, unsigned alto, size_t paso,
                      unsigned franja, uint32_t *destino, size_t pasoDestino) {
    static const uint16_t lcd[3][3] = {{256, 256, 196}, {256, 256, 196}, {196, 196, 160}};
    static const uint16_t crt[3][3] = {{236, 236, 236}, {256, 256, 256}, {138, 138, 138}};
    if (ancho == 0 || alto == 0) return;
    if (franja == 0 || franja > alto) franja = alto;
    switch (tipo) {
    case EmuFiltroTipoSuave:
        suavizar(origen, ancho, alto, paso, franja, destino, pasoDestino);
        break;
    case EmuFiltroTipoLCD:
        rejilla(origen, ancho, alto, paso, destino, pasoDestino, lcd);
        break;
    case EmuFiltroTipoCRT:
        rejilla(origen, ancho, alto, paso, destino, pasoDestino, crt);
        break;
    default:
        for (unsigned y = 0; y < alto; y++)
            for (unsigned x = 0; x < ancho; x++) destino[y * pasoDestino + x] = origen[y * paso + x] & 0xFFFFFFu;
        break;
    }
}
