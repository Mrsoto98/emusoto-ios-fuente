#include "EmuFiltros.h"
#include <math.h>
#include <pthread.h>
#include <stdbool.h>
#include <string.h>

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

// MARK: Mejorar los dibujos de la DS

enum { DSAncho = 256, DSAlto = 192, Margen = 3, FilaDS = DSAncho + Margen * 2, FilasDS = DSAlto + Margen * 2, EscalaMaxima = 4 };

/// Cómo se corta la esquina de un píxel. El orden es el de las tablas de `pesos`.
enum { CorteRedondo, CorteRecto, CorteTumbado, CorteEmpinado, CorteDoble, NumCortes };

/// Un píxel visto desde una de sus esquinas: `u` y `v` son los dos lados que la forman, y llevan a los vecinos.
/// Abajo a la derecha, abajo a la izquierda, arriba a la izquierda y arriba a la derecha.
static const int ladoU[4][2] = {{1, 0}, {0, 1}, {-1, 0}, {0, -1}};
static const int ladoV[4][2] = {{0, 1}, {-1, 0}, {0, -1}, {1, 0}};

/// Lo que hace falta saber de una pantalla para redibujarla
typedef struct {
    /// Los píxeles de la DS, con los del borde repetidos alrededor
    uint32_t nativa[FilasDS][FilaDS];
    /// Si todo el píxel de la DS es de un color. Si no, es que ahí hay 3D en HD
    uint8_t liso[FilasDS][FilaDS];
    /// Diferencia de color entre un píxel y el de abajo a la derecha, y entre el de su derecha y el de abajo
    float bajada[FilasDS][FilaDS], subida[FilasDS][FilaDS];
    /// Las esquinas que se cortan, dos bits cada una: 1, se corta; 2, se corta claramente
    uint8_t esquinas[FilasDS][FilaDS];
} PantallaDS;

static PantallaDS pantallas[2];
/// Parte del color del vecino que lleva cada punto, de 0 a 256
static uint16_t pesos[EscalaMaxima + 1][4][NumCortes][EscalaMaxima * EscalaMaxima];

static void prepararPesosDe(unsigned escala) {
    for (int k = 0; k < 4; k++) {
        for (int corte = 0; corte < NumCortes; corte++) {
            const bool tumbado = corte == CorteTumbado || corte == CorteDoble, empinado = corte == CorteEmpinado || corte == CorteDoble;
            const float origen = corte == CorteRedondo ? 0.70710678f : tumbado ? 0.25f : 0.5f;
            const float dx = tumbado ? 2 : 1, dy = empinado ? -2 : -1, largo = sqrtf(dx * dx + dy * dy);
            for (unsigned i = 0; i < escala * escala; i++) {
                const float x = ((float)(i % escala) + 0.5f) / (float)escala - 0.5f, y = ((float)(i / escala) + 0.5f) / (float)escala - 0.5f;
                const float u = x * (float)ladoU[k][0] + y * (float)ladoU[k][1], v = x * (float)ladoV[k][0] + y * (float)ladoV[k][1];
                const float lado = (u * -dy + (v - origen) * dx) / largo * (float)escala;
                const float t = fmaxf(0, fminf(1, lado / 1.41421356f + 0.5f));
                pesos[escala][k][corte][i] = (uint16_t)lrintf(t * t * (3 - 2 * t) * 256);
            }
        }
    }
}

static void prepararPesos(void) {
    for (unsigned escala = 1; escala <= EscalaMaxima; escala++) prepararPesosDe(escala);
}

/// Lo distintos que se ven dos colores, de 0 a 255.
static inline float distancia(uint32_t a, uint32_t b) {
    const float r = (float)((int)(a >> 16 & 0xFF) - (int)(b >> 16 & 0xFF));
    const float g = (float)((int)(a >> 8 & 0xFF) - (int)(b >> 8 & 0xFF));
    const float az = (float)((int)(a & 0xFF) - (int)(b & 0xFF));
    const float y = 0.2627f * r + 0.6780f * g + 0.0593f * az;
    const float cb = (az - y) * 0.5315f, cr = (r - y) * 0.6782f;
    return sqrtf(y * y + cb * cb + cr * cr);
}

static inline bool iguales(uint32_t a, uint32_t b) { return distancia(a, b) < 30; }

static inline uint32_t mezclar(uint32_t a, uint32_t b, uint32_t parte) {
    const uint32_t rb = ((a & 0xFF00FFu) * (256 - parte) + (b & 0xFF00FFu) * parte) >> 8 & 0xFF00FFu;
    const uint32_t g = ((a & 0x00FF00u) * (256 - parte) + (b & 0x00FF00u) * parte) >> 8 & 0x00FF00u;
    return rb | g;
}

/// Saca de la imagen los píxeles de la DS y mira cuáles son lisos.
static void leerPantalla(PantallaDS *p, const uint32_t *origen, unsigned escala, size_t paso) {
    for (unsigned y = 0; y < DSAlto; y++) {
        const uint32_t *fila = origen + (size_t)y * escala * paso;
        const uint32_t *centro = fila + escala / 2 * paso + escala / 2, *ultima = fila + (escala - 1) * paso;
        uint32_t *n = p->nativa[y + Margen];
        uint8_t *l = p->liso[y + Margen];
        for (unsigned x = 0; x < DSAncho; x++) {
            const uint32_t a = fila[x * escala];
            n[x + Margen] = centro[x * escala] & 0xFFFFFFu;
            l[x + Margen] = (((a ^ fila[x * escala + escala - 1]) | (a ^ ultima[x * escala]) | (a ^ ultima[x * escala + escala - 1])) & 0xFFFFFFu) == 0;
        }
        for (unsigned i = 0; i < Margen; i++) {
            n[i] = n[Margen];
            l[i] = l[Margen];
            n[Margen + DSAncho + i] = n[Margen + DSAncho - 1];
            l[Margen + DSAncho + i] = l[Margen + DSAncho - 1];
        }
    }
    for (unsigned i = 0; i < Margen; i++) {
        memcpy(p->nativa[i], p->nativa[Margen], sizeof p->nativa[0]);
        memcpy(p->liso[i], p->liso[Margen], sizeof p->liso[0]);
        memcpy(p->nativa[Margen + DSAlto + i], p->nativa[Margen + DSAlto - 1], sizeof p->nativa[0]);
        memcpy(p->liso[Margen + DSAlto + i], p->liso[Margen + DSAlto - 1], sizeof p->liso[0]);
    }
}

/// Decide qué p->esquinas se cortan. Donde se juntan cuatro píxeles, se cortan los dos de la diagonal con más contraste.
static void buscarEsquinas(PantallaDS *p) {
    for (unsigned y = 0; y + 1 < FilasDS; y++) {
        const uint32_t *n = p->nativa[y], *s = p->nativa[y + 1];
        for (unsigned x = 0; x + 1 < FilaDS; x++) p->bajada[y][x] = distancia(n[x], s[x + 1]);
        for (unsigned x = 0; x + 1 < FilaDS; x++) p->subida[y][x] = distancia(n[x + 1], s[x]);
    }
    memset(p->esquinas, 0, sizeof p->esquinas);
    for (unsigned y = Margen - 1; y < Margen + DSAlto; y++) {
        for (unsigned x = Margen - 1; x < Margen + DSAncho; x++) {
            const uint32_t e = p->nativa[y][x], f = p->nativa[y][x + 1], h = p->nativa[y + 1][x], i = p->nativa[y + 1][x + 1];
            // Con un lado del mismo color a cada parte no hay esquina que cortar
            if ((e == f && h == i) || (e == h && f == i)) continue;
            const float hf = p->subida[y][x - 1] + p->subida[y - 1][x] + p->subida[y + 1][x] + p->subida[y][x + 1] + 4 * p->subida[y][x];
            const float ei = p->bajada[y][x - 1] + p->bajada[y - 1][x] + p->bajada[y + 1][x] + p->bajada[y][x + 1] + 4 * p->bajada[y][x];
            if (hf < ei) {
                const uint8_t c = 3.6f * hf < ei ? 2 : 1;
                if (e != f && e != h) p->esquinas[y][x] |= c;
                if (i != f && i != h) p->esquinas[y + 1][x + 1] |= (uint8_t)(c << 4);
            } else if (ei < hf) {
                const uint8_t c = 3.6f * ei < hf ? 2 : 1;
                if (f != e && f != i) p->esquinas[y][x + 1] |= (uint8_t)(c << 2);
                if (h != e && h != i) p->esquinas[y + 1][x] |= (uint8_t)(c << 6);
            }
        }
    }
}

/// Si el píxel y los que lo rodean son todos lisos: al lado del 3D en HD no se toca nada.
static inline bool rodeadoDeLisos(const PantallaDS *p, unsigned x, unsigned y) {
    for (unsigned j = y - 1; j <= y + 1; j++)
        if (!(p->liso[j][x - 1] & p->liso[j][x] & p->liso[j][x + 1])) return false;
    return true;
}

static void redibujarPixel(const PantallaDS *pantalla, unsigned x, unsigned y, uint32_t *destino, unsigned escala, size_t paso) {
    const uint32_t *p = &pantalla->nativa[y][x];
    const unsigned marcas = pantalla->esquinas[y][x];
    const uint32_t e = p[0];
    uint32_t punto[EscalaMaxima * EscalaMaxima];
    for (unsigned i = 0; i < escala * escala; i++) punto[i] = e;
    for (unsigned k = 0; k < 4; k++) {
        const unsigned marca = marcas >> k * 2 & 3;
        if (marca == 0) continue;
        const ptrdiff_t u = ladoU[k][0] + ladoU[k][1] * FilaDS, v = ladoV[k][0] + ladoV[k][1] * FilaDS;
        const uint32_t b = p[-v], c = p[u - v], d = p[-u], f = p[u], g = p[v - u], h = p[v], i = p[u + v];
        const bool anterior = marcas >> ((k + 3) & 3) * 2 & 3, siguiente = marcas >> ((k + 1) & 3) * 2 & 3;
        const bool recta = marca == 2
            || !((anterior && !iguales(e, g)) || (siguiente && !iguales(e, c))
                 || (iguales(g, h) && iguales(h, i) && iguales(i, f) && iguales(f, c) && !iguales(e, i)));
        unsigned corte = CorteRedondo;
        if (recta) {
            const float fg = distancia(f, g), hc = distancia(h, c);
            const bool tumbado = 2.2f * fg <= hc && e != g && d != g, empinado = 2.2f * hc <= fg && e != c && b != c;
            corte = tumbado ? (empinado ? CorteDoble : CorteTumbado) : empinado ? CorteEmpinado : CorteRecto;
        }
        const uint32_t vecino = distancia(e, f) <= distancia(e, h) ? f : h;
        const uint16_t *peso = pesos[escala][k][corte];
        for (unsigned j = 0; j < escala * escala; j++) punto[j] = mezclar(punto[j], vecino, peso[j]);
    }
    for (unsigned j = 0; j < escala; j++) memcpy(destino + j * paso, punto + j * escala, escala * sizeof(uint32_t));
}

void EmuFiltroDibujosDS(unsigned pantalla, const uint32_t *origen, unsigned escala, size_t paso, uint32_t *destino,
                        unsigned escalaDestino, size_t pasoDestino) {
    if (pantalla > 1 || escala == 0 || escalaDestino > EscalaMaxima || escalaDestino % escala != 0) return;
    static pthread_once_t preparados = PTHREAD_ONCE_INIT;
    pthread_once(&preparados, prepararPesos);
    PantallaDS *p = &pantallas[pantalla];
    const unsigned veces = escalaDestino / escala, ancho = DSAncho * escala;
    const uint32_t *desde = origen + (size_t)pantalla * DSAlto * escala * paso;
    uint32_t *hasta = destino + (size_t)pantalla * DSAlto * escalaDestino * pasoDestino;
    for (unsigned y = 0; y < DSAlto * escalaDestino; y++) {
        const uint32_t *fila = desde + (size_t)(y / veces) * paso;
        uint32_t *d = hasta + (size_t)y * pasoDestino;
        if (y % veces != 0) memcpy(d, d - pasoDestino, (size_t)ancho * veces * sizeof(uint32_t));
        else if (veces == 1) memcpy(d, fila, ancho * sizeof(uint32_t));
        else for (unsigned x = 0; x < ancho * veces; x++) d[x] = fila[x / veces];
    }
    leerPantalla(p, desde, escala, paso);
    buscarEsquinas(p);
    for (unsigned y = 0; y < DSAlto; y++) {
        for (unsigned x = 0; x < DSAncho; x++) {
            if (!p->esquinas[y + Margen][x + Margen] || !rodeadoDeLisos(p, x + Margen, y + Margen)) continue;
            redibujarPixel(p, x + Margen, y + Margen, hasta + ((size_t)y * pasoDestino + x) * escalaDestino, escalaDestino, pasoDestino);
        }
    }
}
