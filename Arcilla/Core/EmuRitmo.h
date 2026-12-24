// El ritmo del juego: cada fotograma se hace siguiendo los refrescos de la pantalla, y no un reloj aparte.
// La consola va a 59,8 imágenes por segundo y la pantalla a 60: con dos relojes, cada pocos segundos una
// imagen se quedaba de más o se perdía, y se notaba como un tironcillo. Las cuentas están en framepacer.cpp,
// que es el mismo archivo que en Android. Todos los tiempos, en nanosegundos de CACurrentMediaTime().
#pragma once
#include <stdint.h>

#ifdef __cplusplus
extern "C" {
#endif

/// Al empezar un juego. ips: las imágenes por segundo de la consola.
void EmuRitmoPreparar(double ips);

/// Después de una pausa o de acelerar.
void EmuRitmoReiniciar(void);

/// En cada refresco de la pantalla, desde cualquier hilo.
void EmuRitmoRefresco(int64_t momento);

/// Cuándo hay que empezar a hacer el siguiente fotograma. Puede haber pasado ya: si el móvil se ha retrasado,
/// hay que hacerlo enseguida para recuperar el tiempo perdido.
int64_t EmuRitmoSiguiente(int64_t ahora);

/// Veces más rápido que la consola que va el juego para seguir a la pantalla (muy cerca de 1).
double EmuRitmoVelocidad(void);

#ifdef __cplusplus
}
#endif
