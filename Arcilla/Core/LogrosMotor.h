// RetroAchievements: une rcheevos (rc_client) con el motor de DS. Aquí solo hay C, sin nada de iOS, para poder probarlo aparte.
// La conexión a internet y lo que ve Swift están en EmuLogros.m.
//
// Menos donde se diga otra cosa, todo se llama desde el hilo del núcleo.
#ifndef LogrosMotor_h
#define LogrosMotor_h

#include <stdbool.h>
#include <stddef.h>
#include <stdint.h>
#include "libretro.h"
#include "rc_client.h"

#ifdef __cplusplus
extern "C" {
#endif

typedef struct {
    /// Hay que pedir algo al servidor. La respuesta llega con `LogrosRespuesta`.
    /// `datos` puede ser NULL (GET). No guardar los punteros.
    void (*pedir)(uint32_t numero, const char *url, const char *datos, const char *tipo);
    /// Lo que cuenta rc_client: logro conseguido, reto, marcador…
    void (*evento)(const rc_client_event_t *evento);
    /// El juego ya tiene sus logros (RC_OK) o no se ha podido. Solo se llama una vez con un error; luego se reintenta en silencio
    void (*cargado)(int resultado, const char *error);
    void (*registro)(const char *mensaje);
} LogrosAvisos;

typedef struct {
    /// Archivo del juego
    const char *juego;
    const char *usuario;
    /// La llave que da el servidor al entrar, no la contraseña
    const char *llave;
    /// Modo Hardcore: no se puede cambiar con el juego abierto
    bool duro;
    /// Contar en la web por dónde se va en el juego
    bool presencia;
} LogrosOpciones;

/// El motor dice dónde está la memoria de la consola (RETRO_ENVIRONMENT_SET_MEMORY_MAPS). Se copia.
void LogrosMapa(const struct retro_memory_map *mapa);

/// Con el juego ya abierto. Falso si no se reconoce el archivo.
bool LogrosAbrir(const LogrosOpciones *opciones, const LogrosAvisos *avisos);
bool LogrosAbiertos(void);
bool LogrosDuros(void);

/// Después de cada vuelta del núcleo.
void LogrosVuelta(void);
/// En pausa, para que sigan llegando las respuestas.
void LogrosPausa(void);
/// Se ha reiniciado la consola.
void LogrosReiniciar(void);

/// Por dónde van los logros a medias, para guardarlo con cada momento. Hay que liberarlo con free. NULL: nada que guardar.
uint8_t *LogrosGuardar(size_t *tam);
/// Al volver a un momento. Sin datos, los logros a medias empiezan de cero.
void LogrosCargar(const uint8_t *datos, size_t tam);

/// Antes de cerrar el juego. Las respuestas que lleguen después se ignoran.
void LogrosCerrar(void);

/// Desde cualquier hilo. `estado`: el código HTTP, o RC_API_SERVER_RESPONSE_RETRYABLE_CLIENT_ERROR si no ha habido respuesta.
void LogrosRespuesta(uint32_t numero, int estado, const char *cuerpo, size_t tam);

/// Desde cualquier hilo: da el cliente a `usar` sin que se pueda cerrar mientras tanto. Falso si no hay juego con logros.
bool LogrosMirar(void (*usar)(rc_client_t *cliente, void *dato), void *dato);

/// Desde cualquier hilo: el número con el que RetroAchievements conoce un juego de DS.
bool LogrosHuella(const char *juego, char huella[33]);

#ifdef __cplusplus
}
#endif

#endif
