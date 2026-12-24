// El reloj de la consola sigue la hora del iPhone.
//
// Azahar (3DS) y PPSSPP (PSP) solo miran la hora al abrir el juego y desde ahí cuentan mientras el juego se mueve: el reloj se
// atrasaba lo que durase el menú o el rato fuera de la app, y un momento guardado traía su hora vieja. No tienen opción para
// corregirlo: a Azahar se le ha añadido una función (parches/LEEME.md) y en PPSSPP se corrige en su memoria. (melonDS DS sí la tiene: melonds_start_time_mode. mGBA ya mira siempre la hora.)
#pragma once

#include <stdint.h>

/// `emusoto_clock_sync` de nuestro Azahar: pone el reloj en `ahora` (milisegundos desde el año 2000) si va más de `detras` por
/// detrás o de `delante` por delante, y devuelve cuánto lo ha movido.
typedef int64_t (*EmuRelojSincronizar)(int64_t ahora, int64_t detras, int64_t delante);

/// Con el juego ya abierto. `funcion` es cualquiera del núcleo: sirve para encontrarlo.
/// `sincronizar`: la función de Azahar, o NULL con los demás.
/// En PSP, los sitios de la memoria son los de un núcleo exacto: con otro (o con DS y Game Boy) no hace nada.
void EmuRelojPreparar(const void *funcion, EmuRelojSincronizar sincronizar);

/// Después de cada vuelta del núcleo y en su mismo hilo.
void EmuRelojVuelta(void);

/// Un momento guardado trae la hora de cuando se guardó.
void EmuRelojMomentoCargado(void);
