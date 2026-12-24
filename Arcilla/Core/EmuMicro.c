#include "EmuMicro.h"

#include <stdatomic.h>

// Anillo de un productor (el sonido) y un consumidor (el juego)
#define CAPACIDAD (1u << 14)
static int16_t anillo[CAPACIDAD];
static _Atomic uint32_t escrito, leido;
static _Atomic double frecuencia = 44100;

// Del productor: la última muestra de antes y por dónde va entre ella y la siguiente
static float anterior;
static double fase;
// Del consumidor
static float ultima;

void EmuMicroFrecuencia(double hz) {
    if (hz > 0) atomic_store(&frecuencia, hz);
}

void EmuMicroVaciar(void) {
    atomic_store(&leido, atomic_load(&escrito));
    anterior = 0;
    fase = 0;
}

void EmuMicroMeter(const float *muestras, size_t n, double hz) {
    if (!muestras || hz <= 0) return;
    const double paso = hz / atomic_load_explicit(&frecuencia, memory_order_relaxed);
    uint32_t w = atomic_load_explicit(&escrito, memory_order_relaxed);
    const uint32_t r = atomic_load_explicit(&leido, memory_order_acquire);
    for (size_t i = 0; i < n; i++) {
        const float actual = muestras[i];
        for (; fase < 1; fase += paso) {
            if (w - r >= CAPACIDAD) continue;  // Nadie lee: se pierde
            float v = (anterior + (actual - anterior) * (float)fase) * 32767.0f;
            v = v > 32767.0f ? 32767.0f : (v < -32768.0f ? -32768.0f : v);
            anillo[w++ & (CAPACIDAD - 1)] = (int16_t)v;
        }
        fase -= 1;
        anterior = actual;
    }
    atomic_store_explicit(&escrito, w, memory_order_release);
}

void EmuMicroSacar(int16_t *destino, size_t n) {
    const uint32_t w = atomic_load_explicit(&escrito, memory_order_acquire);
    uint32_t r = atomic_load_explicit(&leido, memory_order_relaxed);
    uint32_t hay = w - r;
    const double hz = atomic_load_explicit(&frecuencia, memory_order_relaxed);
    if (hay > CAPACIDAD) hay = 0;
    // Con más de una décima de segundo esperando, el juego oiría con retraso: se salta lo viejo
    const uint32_t tope = (uint32_t)(hz * 0.1) + (uint32_t)n;
    const uint32_t dejar = (uint32_t)(hz * 0.03) + (uint32_t)n;
    if (hay > tope) {
        r = w - dejar;
        hay = dejar;
    }
    for (size_t i = 0; i < n; i++) {
        if (i < hay) {
            destino[i] = anillo[(r + (uint32_t)i) & (CAPACIDAD - 1)];
            ultima = destino[i];
        } else {
            ultima *= 0.98f;
            destino[i] = (int16_t)ultima;
        }
    }
    atomic_store_explicit(&leido, r + (hay < n ? hay : (uint32_t)n), memory_order_release);
}
