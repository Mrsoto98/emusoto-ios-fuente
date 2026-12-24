#include "Emu7z.h"

#include <errno.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <sys/stat.h>

#include "LZMA/7z.h"
#include "LZMA/7zAlloc.h"
#include "LZMA/7zCrc.h"
#include "LZMA/7zFile.h"
#include "LZMA/Lzma2Dec.h"
#include "LZMA/LzmaDec.h"

// SzArEx_Extract saca el bloque entero a la memoria, y un juego de 3DS no cabe. Aquí se lee el índice con la biblioteca de 7-Zip y el
// contenido se va escribiendo a trozos.

enum { TROZO = 1 << 18, NOMBRE = 1024 };
static const uint32_t DICCIONARIO_MAXIMO = 512u << 20;

static const ISzAlloc memoria = { SzAlloc, SzFree };

static const uint32_t COPIA = 0, LZMA2 = 0x21, LZMA = 0x30101, CLAVE = 0x6F10701;

bool Emu7zEs(const char *archivo) {
    static const unsigned char firma[6] = { '7', 'z', 0xBC, 0xAF, 0x27, 0x1C };
    unsigned char inicio[6];
    FILE *f = fopen(archivo, "rb");
    if (!f) return false;
    bool es = fread(inicio, 1, 6, f) == 6 && memcmp(inicio, firma, 6) == 0;
    fclose(f);
    return es;
}

/// El nombre viene en UTF-16. Falso si no cabe o si apunta fuera de la carpeta.
static bool nombreDe(const CSzArEx *indice, uint32_t i, char *nombre) {
    UInt16 ancho[NOMBRE];
    size_t largo = SzArEx_GetFileNameUtf16(indice, i, NULL);
    if (largo < 2 || largo > NOMBRE) return false;
    SzArEx_GetFileNameUtf16(indice, i, ancho);
    size_t n = 0;
    for (size_t j = 0; j + 1 < largo; j++) {
        uint32_t c = ancho[j];
        if (c >= 0xD800 && c < 0xDC00 && j + 2 < largo && ancho[j + 1] >= 0xDC00 && ancho[j + 1] < 0xE000) {
            c = 0x10000 + ((c - 0xD800) << 10) + (ancho[++j] - 0xDC00);
        }
        if (n + 5 > NOMBRE || c == 0) return false;
        if (c == '\\') c = '/';
        if (c < 0x80) nombre[n++] = (char)c;
        else if (c < 0x800) { nombre[n++] = (char)(0xC0 | c >> 6); nombre[n++] = (char)(0x80 | (c & 0x3F)); }
        else if (c < 0x10000) { nombre[n++] = (char)(0xE0 | c >> 12); nombre[n++] = (char)(0x80 | (c >> 6 & 0x3F)); nombre[n++] = (char)(0x80 | (c & 0x3F)); }
        else { nombre[n++] = (char)(0xF0 | c >> 18); nombre[n++] = (char)(0x80 | (c >> 12 & 0x3F)); nombre[n++] = (char)(0x80 | (c >> 6 & 0x3F)); nombre[n++] = (char)(0x80 | (c & 0x3F)); }
    }
    nombre[n] = 0;
    if (nombre[0] == '/') return false;
    for (const char *p = nombre; p; p = strchr(p, '/')) {
        if (*p == '/') p++;
        if (strncmp(p, "..", 2) == 0 && (p[2] == '/' || p[2] == 0)) return false;
    }
    return true;
}

static FILE *crear(const char *carpeta, const char *nombre) {
    size_t base = strlen(carpeta);
    char *ruta = malloc(base + strlen(nombre) + 2);
    if (!ruta) return NULL;
    sprintf(ruta, "%s/%s", carpeta, nombre);
    for (char *p = strchr(ruta + base + 1, '/'); p; p = strchr(p + 1, '/')) {
        *p = 0;
        mkdir(ruta, 0755);
        *p = '/';
    }
    FILE *f = fopen(ruta, "wb");
    free(ruta);
    return f;
}

/// Un bloque se descomprime seguido y lleva uno o varios archivos, uno detrás de otro.
typedef struct {
    const CSzArEx *indice;
    const char *carpeta;
    const bool *quiere;
    uint32_t archivo, fin;
    uint64_t queda;
    uint32_t crc;
    FILE *salida;
    void *contexto;
    void (*avance)(void *, uint64_t, uint64_t);
    uint64_t hecho, total;
} Reparto;

static Emu7zResultado abrirSiguiente(Reparto *r) {
    r->queda = SzArEx_GetFileSize(r->indice, r->archivo);
    r->crc = CRC_INIT_VAL;
    if (!r->quiere[r->archivo]) return Emu7zBien;
    char nombre[NOMBRE];
    if (!nombreDe(r->indice, r->archivo, nombre)) return Emu7zNoVale;
    r->salida = crear(r->carpeta, nombre);
    return r->salida ? Emu7zBien : Emu7zSitio;
}

static Emu7zResultado cerrarActual(Reparto *r) {
    if (r->salida) {
        bool escrito = fclose(r->salida) == 0;
        r->salida = NULL;
        if (!escrito) return Emu7zSitio;
        if (SzBitWithVals_Check(&r->indice->CRCs, r->archivo) && r->indice->CRCs.Vals[r->archivo] != CRC_GET_DIGEST(r->crc)) return Emu7zNoVale;
    }
    r->archivo++;
    return Emu7zBien;
}

static Emu7zResultado repartir(Reparto *r, const unsigned char *datos, size_t n) {
    r->hecho += n;
    while (n > 0) {
        if (r->archivo >= r->fin) return Emu7zBien;
        size_t parte = n < r->queda ? n : (size_t)r->queda;
        if (r->salida) {
            if (fwrite(datos, 1, parte, r->salida) != parte) return Emu7zSitio;
            r->crc = CrcUpdate(r->crc, datos, parte);
        }
        datos += parte;
        n -= parte;
        r->queda -= parte;
        while (r->queda == 0) {
            Emu7zResultado resultado = cerrarActual(r);
            if (resultado != Emu7zBien) return resultado;
            if (r->archivo >= r->fin) break;
            if ((resultado = abrirSiguiente(r)) != Emu7zBien) return resultado;
        }
    }
    if (r->avance) r->avance(r->contexto, r->hecho < r->total ? r->hecho : r->total, r->total);
    return Emu7zBien;
}

static Emu7zResultado sacarBloque(FILE *f, const CSzArEx *indice, uint32_t b, Reparto *r) {
    const CSzAr *db = &indice->db;
    const Byte *datosBloque = db->CodersData + db->FoCodersOffsets[b];
    CSzData lector = { datosBloque, db->FoCodersOffsets[b + 1] - db->FoCodersOffsets[b] };
    CSzFolder bloque;
    if (SzGetNextFolderItem(&bloque, &lector) != SZ_OK) return Emu7zNoVale;
    for (uint32_t i = 0; i < bloque.NumCoders; i++) {
        if (bloque.Coders[i].MethodID == CLAVE) return Emu7zNoVale;
    }
    if (bloque.NumCoders != 1 || bloque.NumPackStreams != 1) return Emu7zMetodo;
    const CSzCoderInfo *metodo = &bloque.Coders[0];
    const Byte *props = datosBloque + metodo->PropsOffset;
    uint32_t paquete = db->FoStartPackStreamIndex[b];
    uint64_t porLeer = db->PackPositions[paquete + 1] - db->PackPositions[paquete];
    uint64_t porSacar = SzAr_GetFolderUnpackSize(db, b);
    if (fseeko(f, (off_t)(indice->dataPos + db->PackPositions[paquete]), SEEK_SET) != 0) return Emu7zNoVale;

    CLzma2Dec dec;
    Lzma2Dec_CONSTRUCT(&dec);
    if (metodo->MethodID == LZMA) {
        CLzmaProps p;
        if (LzmaProps_Decode(&p, props, metodo->PropsSize) != SZ_OK) return Emu7zNoVale;
        if (p.dicSize > DICCIONARIO_MAXIMO) return Emu7zMemoria;
        if (LzmaDec_Allocate(&dec.decoder, props, metodo->PropsSize, &memoria) != SZ_OK) return Emu7zMemoria;
        LzmaDec_Init(&dec.decoder);
    } else if (metodo->MethodID == LZMA2) {
        if (metodo->PropsSize != 1 || props[0] > 40) return Emu7zNoVale;
        // Lo que mide el diccionario, según el formato: 2 o 3 por una potencia de dos
        if (props[0] == 40 || ((uint64_t)(2 | (props[0] & 1)) << (props[0] / 2 + 11)) > DICCIONARIO_MAXIMO) return Emu7zMemoria;
        if (Lzma2Dec_Allocate(&dec, props[0], &memoria) != SZ_OK) return Emu7zMemoria;
        Lzma2Dec_Init(&dec);
    } else if (metodo->MethodID != COPIA) {
        return Emu7zMetodo;
    }

    unsigned char *entrada = malloc(TROZO), *salida = malloc(TROZO);
    Emu7zResultado resultado = entrada && salida ? abrirSiguiente(r) : Emu7zMemoria;
    // Los archivos vacíos van aparte, pero por si acaso
    while (resultado == Emu7zBien && r->queda == 0 && r->archivo < r->fin) {
        resultado = cerrarActual(r);
        if (resultado == Emu7zBien && r->archivo < r->fin) resultado = abrirSiguiente(r);
    }
    size_t hay = 0, usado = 0;
    while (resultado == Emu7zBien && porSacar > 0 && r->archivo < r->fin) {
        if (usado == hay && porLeer > 0) {
            usado = 0;
            hay = fread(entrada, 1, porLeer < TROZO ? (size_t)porLeer : TROZO, f);
            if (hay == 0) { resultado = Emu7zNoVale; break; }
            porLeer -= hay;
        }
        SizeT dentro = hay - usado, fuera = porSacar < TROZO ? (SizeT)porSacar : TROZO;
        if (metodo->MethodID == COPIA) {
            if (fuera > dentro) fuera = dentro;
            dentro = fuera;
            memcpy(salida, entrada + usado, fuera);
        } else {
            ELzmaStatus estado;
            SRes res = metodo->MethodID == LZMA
                ? LzmaDec_DecodeToBuf(&dec.decoder, salida, &fuera, entrada + usado, &dentro, LZMA_FINISH_ANY, &estado)
                : Lzma2Dec_DecodeToBuf(&dec, salida, &fuera, entrada + usado, &dentro, LZMA_FINISH_ANY, &estado);
            if (res != SZ_OK) { resultado = Emu7zNoVale; break; }
        }
        // Ni lee ni saca: falta contenido
        if (dentro == 0 && fuera == 0) { resultado = Emu7zNoVale; break; }
        usado += dentro;
        porSacar -= fuera;
        resultado = repartir(r, salida, fuera);
    }
    if (resultado == Emu7zBien && r->archivo < r->fin) resultado = Emu7zNoVale;
    if (r->salida) { fclose(r->salida); r->salida = NULL; }
    free(entrada);
    free(salida);
    if (metodo->MethodID != COPIA) Lzma2Dec_Free(&dec, &memoria);
    return resultado;
}

Emu7zResultado Emu7zSacar(const char *archivo, const char *carpeta, void *contexto,
                          bool (*interesa)(void *, const char *), void (*avance)(void *, uint64_t, uint64_t)) {
    CFileInStream flujo;
    CLookToRead2 lectura;
    CSzArEx indice;
    if (InFile_Open(&flujo.file, archivo) != 0) return Emu7zNoVale;
    FileInStream_CreateVTable(&flujo);
    LookToRead2_CreateVTable(&lectura, False);
    lectura.realStream = &flujo.vt;
    lectura.bufSize = TROZO;
    lectura.buf = malloc(TROZO);
    if (!lectura.buf) { File_Close(&flujo.file); return Emu7zMemoria; }
    LookToRead2_INIT(&lectura)
    CrcGenerateTable();
    SzArEx_Init(&indice);

    SRes res = SzArEx_Open(&indice, &lectura.vt, &memoria, &memoria);
    Emu7zResultado resultado = res == SZ_OK ? Emu7zBien : res == SZ_ERROR_MEM ? Emu7zMemoria : res == SZ_ERROR_UNSUPPORTED ? Emu7zMetodo : Emu7zNoVale;
    FILE *f = NULL;
    bool *quiere = NULL;
    if (resultado == Emu7zBien) {
        f = fopen(archivo, "rb");
        quiere = calloc(indice.NumFiles + 1, sizeof(bool));
        if (!f) resultado = Emu7zNoVale; else if (!quiere) resultado = Emu7zMemoria;
    }
    if (resultado == Emu7zBien) {
        for (uint32_t i = 0; i < indice.NumFiles; i++) {
            char nombre[NOMBRE];
            quiere[i] = !SzArEx_IsDir(&indice, i) && indice.FileToFolder[i] != (UInt32)-1 && nombreDe(&indice, i, nombre) && interesa(contexto, nombre);
        }
        Reparto r = { .indice = &indice, .carpeta = carpeta, .quiere = quiere, .contexto = contexto, .avance = avance };
        // De cada bloque solo hace falta llegar hasta el último archivo que interesa
        for (int vuelta = 0; vuelta < 2 && resultado == Emu7zBien; vuelta++) {
            for (uint32_t b = 0; b < indice.db.NumFolders && resultado == Emu7zBien; b++) {
                uint32_t desde = indice.FolderToFile[b], fin = desde;
                uint64_t tamano = 0, hasta = 0;
                for (uint32_t i = desde; i < indice.FolderToFile[b + 1]; i++) {
                    tamano += SzArEx_GetFileSize(&indice, i);
                    if (quiere[i]) { fin = i + 1; hasta = tamano; }
                }
                if (fin == desde) continue;
                if (vuelta == 0) { r.total += hasta; continue; }
                r.archivo = desde;
                r.fin = fin;
                resultado = sacarBloque(f, &indice, b, &r);
            }
        }
    }
    free(quiere);
    if (f) fclose(f);
    SzArEx_Free(&indice, &memoria);
    free(lectura.buf);
    File_Close(&flujo.file);
    return resultado;
}
