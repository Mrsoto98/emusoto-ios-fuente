#include "EmuSala.h"

#include <chrono>

#include "localroom.h"

using Reloj = std::chrono::steady_clock;
using std::chrono::microseconds;

static retro_netpacket_callback motor;
static bool hayInterfaz = false;
static bool activa = false;

// Cuándo acabó la última pregunta del motor y cuánto puede esperar todavía a los demás
static Reloj::time_point ultimaPregunta;
static int esperaRestante = 0;
/// Lo que lleva esperando sin que llegue nada de nadie
static microseconds silencio{0};
/// Lo último que mandó el motor fue una orden de anfitrión, y lo que espera son las respuestas de los demás
static bool esperaRespuestas = false;

/// Los paquetes del motor llevan 10 bytes de cabecera: la hora (8), el número de la consola y el tipo, de 0 a 2
static constexpr size_t CABECERA = 10;
static constexpr uint8_t ORDEN = 2;
/// Lo que se espera como mucho a que conteste otro móvil. Por wifi suele tardar entre 3 y 15 ms
static constexpr int ESPERA_MAXIMA = 25000;
/// El anfitrión espera menos aquí, porque el motor sigue luego otros 25 ms por su cuenta y no hay forma de evitarlo
static constexpr int ESPERA_RESPUESTAS = 8000;
/// Si el motor pregunta otra vez antes de esto, es que está parado esperando
static constexpr auto SEGUIDAS = microseconds(20);
/// Si el anfitrión calla tanto, es que se ha ido: el juego sigue sin esperarlo y ya avisará él de que se ha cortado
static constexpr auto SILENCIO_MAXIMO = std::chrono::seconds(2);
/// Si lleva tanto sin preguntar, tenía apagada la conexión: lo que haya llegado ya no vale
static constexpr auto APAGADA = std::chrono::milliseconds(300);

static void RETRO_CALLCONV enviar(int, const void *datos, size_t tam, uint16_t jugador) {
    // Sin datos solo pide que salga lo pendiente, y aquí todo sale al momento
    if (!datos || tam == 0) return;
    if (tam >= CABECERA) esperaRespuestas = static_cast<const uint8_t *>(datos)[9] == ORDEN;
    esperaRestante = esperaRespuestas ? ESPERA_RESPUESTAS : ESPERA_MAXIMA;
    local_room_send(datos, tam, jugador == RETRO_NETPACKET_BROADCAST ? LOCAL_ROOM_EVERYBODY : (uint8_t)jugador);
}

static void RETRO_CALLCONV recibir(void) {
    static uint8_t datos[LOCAL_ROOM_MAX_DATA];
    uint8_t jugador = 0;
    const auto ahora = Reloj::now();
    const auto pasado = ahora - ultimaPregunta;
    if (pasado > APAGADA) {
        while (local_room_receive(datos, &jugador, 0) >= 0) {}
        silencio = microseconds(0);
    }

    // El motor pregunta sin parar mientras espera a los demás: se espera aquí, sin gastar batería.
    // Cuando solo mira si hay algo, pregunta una vez y sigue con el juego, y no hay que frenarlo.
    int espera = 0;
    if (pasado < SEGUIDAS && esperaRestante > 0 && silencio < SILENCIO_MAXIMO) espera = esperaRestante < 1000 ? esperaRestante : 1000;
    bool primero = true;
    while (true) {
        const int tam = local_room_receive(datos, &jugador, primero ? espera : 0);
        if (tam < 0) break;
        primero = false;
        esperaRestante = esperaRespuestas ? ESPERA_RESPUESTAS : ESPERA_MAXIMA;
        silencio = microseconds(0);
        if (tam >= (int)CABECERA && datos[9] <= ORDEN) motor.receive(datos, (size_t)tam, jugador);
    }
    ultimaPregunta = Reloj::now();
    if (primero && espera > 0) {
        const auto esperado = std::chrono::duration_cast<microseconds>(ultimaPregunta - ahora);
        esperaRestante -= (int)esperado.count();
        silencio += esperado;
    }
    // El motor se quedaría otro rato dando vueltas, y lo repite muchas veces en cada imagen: con el anfitrión perdido, el
    // juego estaría parado medio minuto. Un paquete vacío le dice que no hay nada y sigue. Cuando espera respuestas no
    // sirve, porque volvería a preguntar.
    const bool agotada = pasado < SEGUIDAS && esperaRestante <= 0;
    if (primero && !esperaRespuestas && (agotada || silencio >= SILENCIO_MAXIMO || local_room_player() < 0)) {
        static const uint8_t vacio[CABECERA] = {};
        motor.receive(vacio, sizeof(vacio), 0);
        esperaRestante = ESPERA_MAXIMA;
        return;
    }
    // Pasó un rato entre dos preguntas: la siguiente espera empieza de cero
    if (pasado >= SEGUIDAS) esperaRestante = esperaRespuestas ? ESPERA_RESPUESTAS : ESPERA_MAXIMA;
}

void EmuSalaInterfaz(const struct retro_netpacket_callback *interfaz) {
    activa = false;
    hayInterfaz = interfaz && interfaz->start && interfaz->receive;
    if (hayInterfaz) motor = *interfaz;
}

void EmuSalaVuelta(void) {
    if (!hayInterfaz) return;
    const int jugador = local_room_player();
    if (jugador >= 0 && !activa) {
        activa = true;
        motor.start((uint16_t)jugador, enviar, recibir);
    } else if (jugador < 0 && activa) {
        EmuSalaCerrar();
    }
    if (activa && motor.poll) motor.poll();
}

void EmuSalaCerrar(void) {
    if (!activa) return;
    activa = false;
    if (motor.stop) motor.stop();
}
