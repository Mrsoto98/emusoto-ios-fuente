#include "EmuSonido.h"

#include <memory>

#include "soundfeeder.h"

static std::unique_ptr<SoundFeeder> sonido;

void EmuSonidoPreparar(double frecuencia, double reserva) {
    sonido = std::make_unique<SoundFeeder>(frecuencia, frecuencia, reserva);
}

void EmuSonidoMeter(const int16_t *datos, size_t marcos) {
    if (sonido) sonido->write(datos, marcos);
}

void EmuSonidoSacar(float *izquierda, float *derecha, size_t n, double velocidad, float volumen) {
    sonido->read(izquierda, derecha, 1, n, velocidad);
    for (size_t i = 0; i < n; i++) {
        izquierda[i] *= volumen;
        if (derecha) derecha[i] *= volumen;
    }
}
