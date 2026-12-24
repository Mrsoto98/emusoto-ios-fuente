#include "EmuRitmo.h"

#include <atomic>

#include "framepacer.h"

static FramePacer ritmo;
static std::atomic<double> velocidad{1.0};

/// Fotogramas que hay que hacer sin esperar, porque los últimos tardaron demasiado. Sin ellos el juego iría más lento.
/// Solo los toca el hilo del juego
static unsigned atrasados = 0;

void EmuRitmoPreparar(double ips) {
    ritmo.configure(ips, 60);
    velocidad = 1.0;
    atrasados = 0;
}

void EmuRitmoReiniciar(void) {
    ritmo.reset();
    atrasados = 0;
}

void EmuRitmoRefresco(int64_t momento) {
    ritmo.onVsync(momento, 0, 0);
}

int64_t EmuRitmoSiguiente(int64_t ahora) {
    if (atrasados > 0) {
        atrasados--;
        return ahora;
    }
    FramePacer::Plan plan = ritmo.next(ahora);
    velocidad = ritmo.getSpeed();
    atrasados = plan.frames - 1;
    return plan.start;
}

double EmuRitmoVelocidad(void) {
    return velocidad;
}
