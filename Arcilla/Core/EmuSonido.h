// El sonido del juego, desde que lo hace el motor hasta que lo pide el altavoz. Las cuentas están en soundfeeder.cpp, que es el
// mismo archivo que en Android: guarda siempre un poco de sonido y, si falta o sobra, lo estira o lo encoge sin cortar la onda.
// Los cortes eran los chasquidos que se oían en todos los juegos.
#pragma once
#include <stddef.h>
#include <stdint.h>

#ifdef __cplusplus
extern "C" {
#endif

/// Al empezar un juego, antes de encender el altavoz.
/// - frecuencia: muestras por segundo del juego. El altavoz las pide a la misma velocidad
/// - reserva: cuántos segundos de sonido se guardan
void EmuSonidoPreparar(double frecuencia, double reserva);

/// Sonido nuevo del juego: izquierda y derecha intercaladas.
void EmuSonidoMeter(const int16_t *datos, size_t marcos);

/// Llena los n marcos que pide el altavoz. No espera a nadie ni pide memoria.
/// - velocidad: veces más rápido que la consola que va el juego
void EmuSonidoSacar(float *izquierda, float *derecha, size_t n, double velocidad, float volumen);

#ifdef __cplusplus
}
#endif
