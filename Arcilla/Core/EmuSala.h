// «Jugar juntos» en DS: une el motor (su interfaz de paquetes de libretro) con la sala que comparten los móviles
// de la misma wifi (localroom.h, el mismo archivo que en Android).
#ifndef EmuSala_h
#define EmuSala_h

#include "libretro.h"

#ifdef __cplusplus
extern "C" {
#endif

/// Lo que da el motor al arrancar, o NULL al abrir otro juego.
void EmuSalaInterfaz(const struct retro_netpacket_callback *interfaz);

/// En el hilo del núcleo, antes de cada vuelta: avisa al motor de que hay sala o de que ya no la hay.
void EmuSalaVuelta(void);

/// En el hilo del núcleo, antes de cerrar el juego.
void EmuSalaCerrar(void);

#ifdef __cplusplus
}
#endif

#endif
