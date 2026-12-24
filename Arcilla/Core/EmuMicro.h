// El sonido del micrófono del iPhone, de camino al motor: lo mete el hilo del sonido y lo saca el del juego.
#pragma once
#include <stddef.h>
#include <stdint.h>

/// Muestras por segundo que quiere el motor.
void EmuMicroFrecuencia(double hz);
/// Olvida lo que quedara sin leer. Solo con el micrófono parado.
void EmuMicroVaciar(void);
/// Mete lo que oye el micrófono, que va a `hz` muestras por segundo. No espera ni pide memoria.
void EmuMicroMeter(const float *muestras, size_t n, double hz);
/// Saca siempre `n` muestras. Si aún no hay tantas, el resto se apaga poco a poco hasta el silencio.
void EmuMicroSacar(int16_t *destino, size_t n);
