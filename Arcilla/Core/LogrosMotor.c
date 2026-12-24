#include "LogrosMotor.h"

#include <pthread.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <time.h>

#include "rc_consoles.h"
#include "rc_hash.h"
#include "rc_libretro.h"

/// Una petición que está en camino o ya contestada
typedef struct Peticion {
    uint32_t numero;
    rc_client_server_callback_t alAcabar;
    void *dato;
    bool contestada;
    int estado;
    char *cuerpo;
    size_t tam;
    struct Peticion *siguiente;
} Peticion;

static LogrosAvisos avisos;
static rc_client_t *cliente;
// Que nadie mire el cliente mientras se cierra
static pthread_mutex_t cerrojoCliente = PTHREAD_MUTEX_INITIALIZER;

static pthread_mutex_t cerrojoPeticiones = PTHREAD_MUTEX_INITIALIZER;
static Peticion *peticiones;
static uint32_t ultimoNumero;

static struct retro_memory_descriptor trozos[64];
static unsigned numTrozos;
static bool mapaNuevo;
static rc_libretro_memory_regions_t memoria;
static bool hayMemoria;

static char huella[33];
static char usuario[128];
static char llave[128];
static bool conDuro, conPresencia;

static enum { PARADO, CARGANDO, LISTO, DESCARTADO } fase;
static bool falloDicho;
static uint64_t reintento;
static uint64_t esperaReintento;
// Se ha vuelto a un momento antes de tener los logros: se aplica al tenerlos
static bool progresoPendiente;
static uint8_t *progreso;
static size_t tamProgreso;

static uint64_t ahoraMs(void) {
    struct timespec t;
    clock_gettime(CLOCK_MONOTONIC, &t);
    return (uint64_t)t.tv_sec * 1000 + (uint64_t)t.tv_nsec / 1000000;
}

// MARK: - Memoria

void LogrosMapa(const struct retro_memory_map *mapa) {
    // La lista es del motor y solo vale durante esta llamada; la memoria a la que apunta dura lo que el juego
    numTrozos = 0;
    if (mapa && mapa->descriptors) {
        numTrozos = mapa->num_descriptors < 64 ? mapa->num_descriptors : 64;
        memcpy(trozos, mapa->descriptors, numTrozos * sizeof(trozos[0]));
    }
    mapaNuevo = true;
}

static void sinInformacion(uint32_t id, rc_libretro_core_memory_info_t *info) {
    (void)id;
    info->data = NULL;
    info->size = 0;
}

static bool prepararMemoria(void) {
    if (!mapaNuevo) return hayMemoria;
    mapaNuevo = false;
    rc_libretro_memory_destroy(&memoria);
    memset(&memoria, 0, sizeof(memoria));
    hayMemoria = false;
    if (!numTrozos) return false;
    // La DSi tiene cuatro veces más memoria, en el mismo sitio
    uint32_t consola = RC_CONSOLE_NINTENDO_DS;
    for (unsigned i = 0; i < numTrozos; i++) {
        if (trozos[i].start == 0x02000000 && trozos[i].len > 0x400000) consola = RC_CONSOLE_NINTENDO_DSI;
    }
    const struct retro_memory_map mapa = {trozos, numTrozos};
    hayMemoria = rc_libretro_memory_init(&memoria, &mapa, sinInformacion, consola) != 0;
    return hayMemoria;
}

static uint32_t leerMemoria(uint32_t direccion, uint8_t *destino, uint32_t cuantos, rc_client_t *c) {
    (void)c;
    return hayMemoria ? rc_libretro_memory_read(&memoria, direccion, destino, cuantos) : 0;
}

// MARK: - Servidor

/// Quita de `r=ping` el texto que cuenta por dónde se va en el juego.
static char *sinPresencia(const char *datos) {
    if (!datos) return NULL;
    char *copia = strdup(datos);
    if (!copia || strncmp(copia, "r=ping", 6) != 0) return copia;
    char *inicio = strstr(copia, "&m=");
    if (inicio) {
        const char *fin = strchr(inicio + 1, '&');
        if (fin) memmove(inicio, fin, strlen(fin) + 1);
        else *inicio = 0;
    }
    return copia;
}

static void pedirAlServidor(const rc_api_request_t *peticion, rc_client_server_callback_t alAcabar, void *dato, rc_client_t *c) {
    (void)c;
    Peticion *p = calloc(1, sizeof(*p));
    if (!p) {
        const rc_api_server_response_t fallo = {NULL, 0, RC_API_SERVER_RESPONSE_CLIENT_ERROR};
        alAcabar(&fallo, dato);
        return;
    }
    p->alAcabar = alAcabar;
    p->dato = dato;
    pthread_mutex_lock(&cerrojoPeticiones);
    const uint32_t numero = p->numero = ++ultimoNumero;
    p->siguiente = peticiones;
    peticiones = p;
    pthread_mutex_unlock(&cerrojoPeticiones);
    char *datos = conPresencia || !peticion->post_data ? NULL : sinPresencia(peticion->post_data);
    avisos.pedir(numero, peticion->url, datos ? datos : peticion->post_data, peticion->content_type);
    free(datos);
}

void LogrosRespuesta(uint32_t numero, int estado, const char *cuerpo, size_t tam) {
    char *copia = malloc(tam + 1);
    if (!copia) tam = 0;
    if (copia) {
        if (tam) memcpy(copia, cuerpo, tam);
        copia[tam] = 0;
    }
    pthread_mutex_lock(&cerrojoPeticiones);
    Peticion *p = peticiones;
    while (p && p->numero != numero) p = p->siguiente;
    if (p && !p->contestada) {
        p->estado = estado;
        p->cuerpo = copia;
        p->tam = tam;
        p->contestada = true;
        copia = NULL;
    }
    pthread_mutex_unlock(&cerrojoPeticiones);
    // Es de un juego que ya se ha cerrado
    free(copia);
}

/// Entrega las respuestas en orden. Todo rc_client corre así en un solo hilo.
static void atenderRespuestas(void) {
    for (;;) {
        pthread_mutex_lock(&cerrojoPeticiones);
        Peticion **sitio = NULL;
        for (Peticion **p = &peticiones; *p; p = &(*p)->siguiente) {
            if ((*p)->contestada) sitio = p;  // la última de la lista es la más antigua
        }
        Peticion *p = sitio ? *sitio : NULL;
        if (p) *sitio = p->siguiente;
        pthread_mutex_unlock(&cerrojoPeticiones);
        if (!p) return;
        const rc_api_server_response_t respuesta = {p->cuerpo ? p->cuerpo : "", p->tam, p->estado};
        p->alAcabar(&respuesta, p->dato);
        free(p->cuerpo);
        free(p);
    }
}

// MARK: - Cargar los logros

static void registro(const char *mensaje, const rc_client_t *c) {
    (void)c;
    if (avisos.registro) avisos.registro(mensaje);
}

static void alEvento(const rc_client_event_t *evento, rc_client_t *c) {
    (void)c;
    avisos.evento(evento);
}

static void olvidarProgreso(void) {
    free(progreso);
    progreso = NULL;
    tamProgreso = 0;
    progresoPendiente = false;
}

static void ponerProgreso(const uint8_t *datos, size_t tam) {
    // Si no vale, rc_client deja los logros a medias como si se empezara de nuevo
    if (tam) rc_client_deserialize_progress_sized(cliente, datos, tam);
    else rc_client_deserialize_progress_sized(cliente, NULL, 0);
}

static bool sinConexion(int resultado) {
    return resultado == RC_NO_RESPONSE || resultado == RC_API_FAILURE || resultado == RC_INVALID_JSON;
}

static void alCargar(int resultado, const char *error, rc_client_t *c, void *dato) {
    (void)c;
    (void)dato;
    if (resultado == RC_OK) {
        fase = LISTO;
        if (progresoPendiente) ponerProgreso(progreso, tamProgreso);
        olvidarProgreso();
        avisos.cargado(RC_OK, NULL);
        return;
    }
    // Sin internet se vuelve a probar, cada vez más tarde: de medio minuto a ocho. Con lo demás (llave caducada, juego sin logros)
    // no serviría de nada
    if (sinConexion(resultado)) {
        fase = PARADO;
        reintento = ahoraMs() + esperaReintento;
        if (esperaReintento < 480000) esperaReintento *= 2;
    } else {
        fase = DESCARTADO;
    }
    if (!falloDicho) avisos.cargado(resultado, error);
    falloDicho = true;
}

static void alEntrar(int resultado, const char *error, rc_client_t *c, void *dato) {
    (void)dato;
    if (resultado == RC_OK) rc_client_begin_load_game(c, huella, alCargar, NULL);
    else alCargar(resultado, error, c, NULL);
}

static void empezarSiHaceFalta(void) {
    if (fase != PARADO || ahoraMs() < reintento) return;
    // Sin memoria, rc_client daría por imposibles todos los logros
    if (!prepararMemoria()) return;
    fase = CARGANDO;
    if (rc_client_get_user_info(cliente)) alEntrar(RC_OK, NULL, cliente, NULL);
    else rc_client_begin_login_with_token(cliente, usuario, llave, alEntrar, NULL);
}

// MARK: - Lo que se usa desde fuera

bool LogrosHuella(const char *juego, char salida[33]) {
    return rc_hash_generate_from_file(salida, RC_CONSOLE_NINTENDO_DS, juego) != 0;
}

bool LogrosAbrir(const LogrosOpciones *o, const LogrosAvisos *a) {
    if (cliente || !LogrosHuella(o->juego, huella)) return false;
    avisos = *a;
    snprintf(usuario, sizeof(usuario), "%s", o->usuario);
    snprintf(llave, sizeof(llave), "%s", o->llave);
    conDuro = o->duro;
    conPresencia = o->presencia;
    fase = PARADO;
    falloDicho = false;
    reintento = 0;
    esperaReintento = 30000;
    olvidarProgreso();
    rc_client_t *nuevo = rc_client_create(leerMemoria, pedirAlServidor);
    if (!nuevo) return false;
    rc_client_enable_logging(nuevo, RC_CLIENT_LOG_LEVEL_WARN, registro);
    rc_client_set_event_handler(nuevo, alEvento);
    rc_client_set_hardcore_enabled(nuevo, conDuro);
    pthread_mutex_lock(&cerrojoCliente);
    cliente = nuevo;
    pthread_mutex_unlock(&cerrojoCliente);
    return true;
}

bool LogrosAbiertos(void) { return cliente != NULL; }
bool LogrosDuros(void) { return cliente && conDuro; }

void LogrosVuelta(void) {
    if (!cliente) return;
    if (mapaNuevo) prepararMemoria();
    atenderRespuestas();
    empezarSiHaceFalta();
    if (fase == LISTO) rc_client_do_frame(cliente);
    else rc_client_idle(cliente);
}

void LogrosPausa(void) {
    if (!cliente) return;
    atenderRespuestas();
    rc_client_idle(cliente);
}

void LogrosReiniciar(void) {
    if (!cliente) return;
    // El motor de DS hace la consola de nuevo, con su memoria en otro sitio
    prepararMemoria();
    olvidarProgreso();
    if (fase == LISTO) rc_client_reset(cliente);
}

uint8_t *LogrosGuardar(size_t *tam) {
    *tam = 0;
    if (!cliente || fase != LISTO) return NULL;
    const size_t cuantos = rc_client_progress_size(cliente);
    uint8_t *datos = cuantos ? malloc(cuantos) : NULL;
    if (!datos) return NULL;
    if (rc_client_serialize_progress_sized(cliente, datos, cuantos) != RC_OK) {
        free(datos);
        return NULL;
    }
    *tam = cuantos;
    return datos;
}

void LogrosCargar(const uint8_t *datos, size_t tam) {
    if (!cliente) return;
    if (fase == LISTO) {
        ponerProgreso(datos, tam);
        return;
    }
    olvidarProgreso();
    progreso = tam ? malloc(tam) : NULL;
    if (progreso) {
        memcpy(progreso, datos, tam);
        tamProgreso = tam;
    }
    progresoPendiente = true;
}

void LogrosCerrar(void) {
    // rc_client no admite respuestas después de cerrarse: se olvidan. Lo que se estaba enviando llega igual al servidor
    pthread_mutex_lock(&cerrojoPeticiones);
    while (peticiones) {
        Peticion *p = peticiones;
        peticiones = p->siguiente;
        free(p->cuerpo);
        free(p);
    }
    pthread_mutex_unlock(&cerrojoPeticiones);
    pthread_mutex_lock(&cerrojoCliente);
    if (cliente) rc_client_destroy(cliente);
    cliente = NULL;
    pthread_mutex_unlock(&cerrojoCliente);
    olvidarProgreso();
    rc_libretro_memory_destroy(&memoria);
    memset(&memoria, 0, sizeof(memoria));
    hayMemoria = false;
    numTrozos = 0;
    mapaNuevo = false;
    fase = PARADO;
}

bool LogrosMirar(void (*usar)(rc_client_t *, void *), void *dato) {
    pthread_mutex_lock(&cerrojoCliente);
    const bool hay = cliente && rc_client_is_game_loaded(cliente);
    if (hay) usar(cliente, dato);
    pthread_mutex_unlock(&cerrojoCliente);
    return hay;
}
