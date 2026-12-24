#include "EmuReloj.h"

#include <dlfcn.h>
#include <mach-o/loader.h>
#include <math.h>
#include <stdbool.h>
#include <stdint.h>
#include <stdlib.h>
#include <string.h>
#include <sys/time.h>
#include <time.h>

#include "EmuLog.h"

// MARK: - Sitios de PPSSPP
//
// Son distancias desde el principio del núcleo y valen solo para el que tiene esa huella (LC_UUID). Al cambiar de versión hay que
// buscarlas otra vez; mientras tanto el reloj queda como lo lleva el núcleo.

// PPSSPP (nucleos/ppsspp_libretro_ios-2026-12-22.zip)
static const uint8_t huellaPPSSPP[16] = {0xDC, 0xE9, 0xC6, 0x38, 0xD9, 0xC1, 0x31, 0xE6, 0x87, 0xB4, 0x29, 0xBE, 0xA3, 0x5F, 0x22, 0xF9};
enum {
    ppssppMicrosegundos = 0x940E4,  // CoreTiming::GetGlobalTimeUs()
    ppssppPonerBase = 0x28D2D4,     // RtcSetBaseTime(int, int)
    ppssppBase = 0xD49270,          // rtcBaseTime (segundos y microsegundos)
    ppssppInicio = 0xD39750,        // start_time
};

// MARK: - Estado

static uint8_t *nucleo;
static EmuRelojSincronizar sincronizar3DS;
static enum { ningunReloj, reloj3DS, relojPSP } tipo;
static time_t ultimaVuelta;
static int vecesExacto;

/// Segundos seguidos en los que se pone la hora exacta
#define VECES_EXACTO 3

static const int64_t unix2000 = 946684800;

void EmuRelojPreparar(const void *funcion, EmuRelojSincronizar sincronizar) {
    tipo = ningunReloj;
    ultimaVuelta = 0;
    vecesExacto = VECES_EXACTO;
    sincronizar3DS = sincronizar;
    if (sincronizar) {
        tipo = reloj3DS;
        return;
    }
    Dl_info sitio;
    if (!funcion || !dladdr(funcion, &sitio) || !sitio.dli_fbase) return;
    nucleo = sitio.dli_fbase;
    const struct mach_header_64 *cabecera = sitio.dli_fbase;
    if (cabecera->magic != MH_MAGIC_64) return;
    const uint8_t *p = (const uint8_t *)(cabecera + 1);
    for (uint32_t i = 0; i < cabecera->ncmds; i++) {
        const struct load_command *orden = (const struct load_command *)p;
        if (orden->cmd == LC_UUID) {
            const uint8_t *huella = ((const struct uuid_command *)p)->uuid;
            if (memcmp(huella, huellaPPSSPP, 16) == 0) tipo = relojPSP;
            break;
        }
        p += orden->cmdsize;
    }
}

void EmuRelojMomentoCargado(void) { vecesExacto = VECES_EXACTO; }

/// `retraso`: segundos que la consola va por detrás. Mientras se juega solo se adelanta, y cuando ya se nota: algunos juegos miden
/// tiempos cortos con este reloj. La hora exacta se pone cuando el juego había estado parado.
static bool hayQueCorregir(double retraso, bool exacto) {
    return retraso >= (exacto ? 2 : 60);
}

/// Lo que marca el reloj del iPhone, con su zona horaria, en milisegundos desde el año 2000.
static int64_t horaLocal(void) {
    struct timeval ahora;
    gettimeofday(&ahora, NULL);
    struct tm local;
    localtime_r(&ahora.tv_sec, &local);
    return ((int64_t)timegm(&local) - unix2000) * 1000 + ahora.tv_usec / 1000;
}

// MARK: - 3DS

static void corregir3DS(bool exacto) {
    // Las reglas de hayQueCorregir, en milisegundos. Con la hora exacta también puede ir hacia atrás
    int64_t movido = sincronizar3DS(horaLocal(), exacto ? 2000 : 60000, exacto ? 2000 : INT64_MAX);
    if (movido) EmuLog("Reloj de la 3DS: iba %lld s por detrás", (long long)(movido / 1000));
}

// MARK: - PSP

static void corregirPSP(bool exacto) {
    const int32_t *base = (const int32_t *)(nucleo + ppssppBase);
    // Todavía no ha empezado
    if (base[0] == 0) return;
    int64_t jugado = ((int64_t (*)(void))(nucleo + ppssppMicrosegundos))();
    int64_t consola = base[0] + (jugado + base[1]) / 1000000;
    int64_t retraso = (int64_t)time(NULL) - consola;
    // Hacia atrás no: hay juegos que miden tiempos con este reloj, y uno negativo podría dejarlos parados
    if (!hayQueCorregir(retraso, exacto)) return;
    int32_t nueva = (int32_t)(base[0] + retraso);
    ((void (*)(int, int))(nucleo + ppssppPonerBase))(nueva, base[1]);
    // PPSSPP deja en 2011 los juegos que fallan con fechas posteriores
    int64_t *inicio = (int64_t *)(nucleo + ppssppInicio);
    if (*inicio > 1325376000) *inicio = nueva;
    EmuLog("Reloj de la PSP: iba %lld s por detrás", (long long)retraso);
}

// MARK: - Vuelta

void EmuRelojVuelta(void) {
    if (tipo == ningunReloj) return;
    // Con una vez por segundo basta
    time_t ahora = time(NULL);
    if (ahora == ultimaVuelta) return;
    // El juego estaba parado (el menú, otra app, el iPhone bloqueado…) o han cambiado la hora del iPhone
    if (ahora < ultimaVuelta || ahora - ultimaVuelta > 1) vecesExacto = VECES_EXACTO;
    ultimaVuelta = ahora;
    bool exacto = vecesExacto > 0;
    if (exacto) vecesExacto--;
    if (tipo == reloj3DS) corregir3DS(exacto);
    else corregirPSP(exacto);
}
