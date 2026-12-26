#import "EmuCore.h"

#import <AVFoundation/AVFoundation.h>
#import <QuartzCore/QuartzCore.h>
#import <UIKit/UIKit.h>

#include <dlfcn.h>
#include <limits.h>
#include <mach/mach_time.h>
#include <os/lock.h>
#include <pthread.h>
#include <stdatomic.h>
#include <string.h>
#include <unistd.h>

#include "libretro.h"
#include "EmuFiltros.h"
#import "EmuLogros.h"
#include "EmuLog.h"
#include "EmuMicro.h"
#include "EmuReloj.h"
#include "EmuRitmo.h"
#include "EmuSonido.h"
#include "EmuSala.h"
#include "EmuVulkan.h"
#include "LogrosMotor.h"
#include "localroom.h"

// MARK: - Funciones del núcleo

typedef struct {
    void (*init)(void);
    void (*deinit)(void);
    void (*get_system_info)(struct retro_system_info *);
    void (*get_system_av_info)(struct retro_system_av_info *);
    void (*set_environment)(retro_environment_t);
    void (*set_video_refresh)(retro_video_refresh_t);
    void (*set_audio_sample)(retro_audio_sample_t);
    void (*set_audio_sample_batch)(retro_audio_sample_batch_t);
    void (*set_input_poll)(retro_input_poll_t);
    void (*set_input_state)(retro_input_state_t);
    void (*set_controller_port_device)(unsigned, unsigned);
    void (*run)(void);
    void (*reset)(void);
    bool (*load_game)(const struct retro_game_info *);
    void (*unload_game)(void);
    size_t (*serialize_size)(void);
    bool (*serialize)(void *, size_t);
    bool (*unserialize)(const void *, size_t);
    void (*cheat_reset)(void);
    void (*cheat_set)(unsigned, bool, const char *);
    void *(*get_memory_data)(unsigned);
    size_t (*get_memory_size)(unsigned);
} Nucleo;

static Nucleo nucleo;
// Cada motor se abre una vez y se queda abierto (cerrar un núcleo libretro no es seguro)
static void *bibliotecaNucleo;
static void *bibliotecas[4];
// Nombre que se le da a la consola (lo pide el juego de DS)
static char nombreUsuario[64] = "emusoto";
static EmuConsola consolaActual;

// «Jugar juntos» en 3DS: funciones de nuestro Azahar que no son de libretro (parches/LEEME.md)
static struct {
    int (*crear)(const char *nombre, uint16_t puerto, int maximo);
    int (*entrar)(const char *nombre, const char *direccion, uint16_t puerto);
    void (*salir)(void);
    int (*miembros)(char *nombres, size_t tam);
} salas3DS;
static EmuRelojSincronizar relojAzahar;
// Lo que ven las cámaras de la 3DS, también de nuestro Azahar
static void (*camaraAzahar)(const uint8_t *rgba, int ancho, int alto, int llenar);
// Entrar en una sala puede tardar segundos en otro hilo, y mientras tanto no se puede cerrar el juego
static pthread_rwlock_t cerrojoSala = PTHREAD_RWLOCK_INITIALIZER;
static bool haySala;

/// 3DS y PSP dibujan con la GPU; las demás, con el procesador
static bool usaGPU(EmuConsola consola) {
    return consola == EmuConsola3DS || consola == EmuConsolaPSP;
}

// MARK: - Estado compartido con los callbacks de C

static EmuCore *instancia;
static EmuGraficos graficosActuales;
static char rutaSistema[1024];
static char rutaPartidas[1024];
static enum retro_pixel_format formatoPixel = RETRO_PIXEL_FORMAT_0RGB1555;
static struct retro_system_av_info infoAV;

static struct retro_hw_render_callback renderGPU;
static bool gpuPedida;
static const void *negociacionVulkan;
static const void *interfazVulkan;
static unsigned ultimoAncho, ultimoAlto;

static atomic_uint botones;
static _Atomic int16_t palancaX, palancaY, derechaX, derechaY;
static _Atomic int16_t tactilX, tactilY;
static atomic_bool tactilPulsado;
// Abrir o cerrar la DS: se ha pedido, y se le está diciendo al motor en esta vuelta
static atomic_bool tapaPedida;
static bool tapaAhora;

static atomic_bool parar;
static atomic_bool pausado;
static atomic_bool enPausa;
static atomic_bool appOculta;
static atomic_bool acelerado;
// Veces más rápido al acelerar (0: sin límite) y cuándo se enseñó la última imagen
static _Atomic double velocidad = 2;
static uint64_t ultimaMostrada;
static _Atomic int filtroActual;
static _Atomic float volumenActual = 1;

// Opciones del núcleo: pares clave/valor en C para que los punteros duren toda la partida
#define MAX_OPCIONES 96
static char *opcionClave[MAX_OPCIONES];
static char *opcionValor[MAX_OPCIONES];
static int numOpciones;
// Han cambiado con el juego abierto y el núcleo aún no lo sabe. Solo en el hilo del núcleo
static bool opcionesNuevas;

static void ponerOpcion(const char *clave, const char *valor) {
    for (int i = 0; i < numOpciones; i++) {
        if (strcmp(opcionClave[i], clave) == 0) {
            free(opcionValor[i]);
            opcionValor[i] = strdup(valor);
            return;
        }
    }
    if (numOpciones >= MAX_OPCIONES) return;
    opcionClave[numOpciones] = strdup(clave);
    opcionValor[numOpciones] = strdup(valor);
    numOpciones++;
}

static const char *leerOpcion(const char *clave) {
    if (!clave) return NULL;
    for (int i = 0; i < numOpciones; i++)
        if (strcmp(opcionClave[i], clave) == 0) return opcionValor[i];
    return NULL;
}

static void borrarOpciones(void) {
    for (int i = 0; i < numOpciones; i++) {
        free(opcionClave[i]);
        free(opcionValor[i]);
    }
    numOpciones = 0;
}

// El idioma de la consola sigue el del teléfono
static NSString *idiomaTelefono(void) {
    NSString *codigo = NSLocale.preferredLanguages.firstObject ?: @"es";
    return [[codigo componentsSeparatedByString:@"-"].firstObject lowercaseString];
}

static unsigned idiomaRetro(void) {
    NSDictionary<NSString *, NSNumber *> *tabla = @{
        @"es" : @(RETRO_LANGUAGE_SPANISH), @"ca" : @(RETRO_LANGUAGE_SPANISH), @"en" : @(RETRO_LANGUAGE_ENGLISH),
        @"fr" : @(RETRO_LANGUAGE_FRENCH), @"it" : @(RETRO_LANGUAGE_ITALIAN), @"pt" : @(RETRO_LANGUAGE_PORTUGUESE_BRAZIL),
        @"ru" : @(RETRO_LANGUAGE_RUSSIAN), @"zh" : @(RETRO_LANGUAGE_CHINESE_SIMPLIFIED), @"de" : @(RETRO_LANGUAGE_GERMAN),
        @"ja" : @(RETRO_LANGUAGE_JAPANESE), @"ko" : @(RETRO_LANGUAGE_KOREAN), @"nl" : @(RETRO_LANGUAGE_DUTCH),
    };
    return (tabla[idiomaTelefono()] ?: @(RETRO_LANGUAGE_ENGLISH)).unsignedIntValue;
}

static const char *idiomaAzahar(void) {
    NSDictionary<NSString *, NSString *> *tabla = @{
        @"es" : @"Spanish", @"ca" : @"Spanish", @"en" : @"English", @"fr" : @"French", @"it" : @"Italian",
        @"pt" : @"Portuguese", @"ru" : @"Russian", @"zh" : @"Simplified Chinese", @"de" : @"German",
        @"ja" : @"Japanese", @"ko" : @"Korean", @"nl" : @"Dutch",
    };
    return (tabla[idiomaTelefono()] ?: @"English").UTF8String;
}

static void prepararOpcionesAzahar(EmuGraficos graficos, NSInteger escala) {
    borrarOpciones();
    char texto[8];
    snprintf(texto, sizeof(texto), "%ld", (long)MAX(1, MIN(escala, 4)));
    ponerOpcion("citra_use_fastinterp", "enabled");
    ponerOpcion("citra_cpu_clock_percentage", "100");
    ponerOpcion("citra_is_new_3ds", "New 3DS");
    ponerOpcion("citra_region_value", "Auto");
    ponerOpcion("citra_language_value", idiomaAzahar());
    ponerOpcion("citra_audio_emulation", "hle");
    ponerOpcion("citra_input_type", "none");
    ponerOpcion("citra_graphics_api", graficos == EmuGraficosVulkan ? "Vulkan" : "Software");
    ponerOpcion("citra_use_hw_shader", "enabled");
    ponerOpcion("citra_use_disk_shader_cache", "enabled");
    // Los efectos nuevos se preparan sin parar el juego (parches/LEEME.md)
    ponerOpcion("citra_async_shader_compilation", "enabled");
    ponerOpcion("citra_resolution_factor", texto);
    ponerOpcion("citra_texture_filter", "none");
    ponerOpcion("citra_texture_sampling", "GameControlled");
    // Las dos pantallas siempre apiladas (400x480): la app recorta y coloca cada una (plan §6.2)
    ponerOpcion("citra_layout_option", "default");
    ponerOpcion("citra_swap_screen", "Top");
    ponerOpcion("citra_render_3d", "off");
    ponerOpcion("citra_use_virtual_sd", "enabled");
    ponerOpcion("citra_use_libretro_save_path", "LibRetro Default");
    // El dedo toca la pantalla de abajo; la palanca derecha no mueve ningún cursor
    ponerOpcion("citra_analog_function", "c_stick");
    ponerOpcion("citra_enable_touch_touchscreen", "enabled");
    ponerOpcion("citra_enable_mouse_touchscreen", "disabled");
    ponerOpcion("citra_enable_motion", "disabled");
}

/// La dirección inalámbrica de la DS de este móvil. Se inventa la primera vez, como en Android (MacAddress.kt).
static void macDS(uint8_t *bytes, char texto[18]) {
    uint8_t mac[6] = {0x00, 0x09, 0xBF};
    NSUserDefaults *datos = NSUserDefaults.standardUserDefaults;
    NSData *guardada = [datos dataForKey:@"macDS"];
    @synchronized(EmuCore.class) {
        if (guardada.length != 3) {
            uint8_t nuevos[3];
            arc4random_buf(nuevos, sizeof(nuevos));
            guardada = [datos dataForKey:@"macDS"] ?: [NSData dataWithBytes:nuevos length:sizeof(nuevos)];
            [datos setObject:guardada forKey:@"macDS"];
        }
    }
    [guardada getBytes:mac + 3 length:3];
    if (bytes) memcpy(bytes, mac, sizeof(mac));
    if (texto) snprintf(texto, 18, "%02x:%02x:%02x:%02x:%02x:%02x", mac[0], mac[1], mac[2], mac[3], mac[4], mac[5]);
}

static void prepararOpcionesMelonDS(void) {
    borrarOpciones();
    ponerOpcion("melonds_console_mode", "ds");
    // Sin BIOS ni firmware de nadie: los del propio motor
    ponerOpcion("melonds_sysfile_mode", "builtin");
    ponerOpcion("melonds_boot_mode", "direct");
    ponerOpcion("melonds_render_mode", "software");
    ponerOpcion("melonds_threaded_renderer", "enabled");
    // Las dos pantallas siempre una encima de otra (256x384): la app recorta y coloca cada una
    ponerOpcion("melonds_number_of_screen_layouts", "1");
    ponerOpcion("melonds_screen_layout1", "top-bottom");
    ponerOpcion("melonds_screen_gap", "0");
    ponerOpcion("melonds_show_cursor", "disabled");
    ponerOpcion("melonds_show_current_layout", "disabled");
    ponerOpcion("melonds_show_bios_warnings", "disabled");
    ponerOpcion("melonds_show_unsupported_features", "disabled");
    ponerOpcion("melonds_mic_input", "silence");
    // Cada móvil es una consola distinta: con la misma dirección los juegos no se distinguen entre ellos
    char mac[18];
    macDS(NULL, mac);
    ponerOpcion("melonds_mac_address_mode", mac);
}

// MARK: - Registro

// GBA, Game Boy y Game Boy Color (mGBA). Sin BIOS: usa la suya propia.
static void prepararOpcionesMGBA(void) {
    borrarOpciones();
    ponerOpcion("mgba_gb_model", "Autodetect");
    ponerOpcion("mgba_use_bios", "OFF");
    ponerOpcion("mgba_skip_bios", "OFF");
    // Sin el marco grande del Super Game Boy: la pantalla queda de 160x144
    ponerOpcion("mgba_sgb_borders", "OFF");
}

// PSP (PPSSPP). Apple no deja generar código, así que va con el intérprete rápido del motor («IR JIT» es su nombre en las opciones)
static void prepararOpcionesPPSSPP(EmuGraficos graficos, NSInteger escala) {
    static const char *const medidas[] = {"480x272", "960x544", "1440x816", "1920x1088"};
    const bool conGPU = graficos == EmuGraficosVulkan;
    borrarOpciones();
    ponerOpcion("ppsspp_backend", conGPU ? "vulkan" : "none");
    ponerOpcion("ppsspp_software_rendering", conGPU ? "disabled" : "enabled");
    ponerOpcion("ppsspp_cpu_core", "IR JIT");
    ponerOpcion("ppsspp_internal_resolution", medidas[conGPU ? MAX(1, MIN(escala, 4)) - 1 : 0]);
    // La pantalla entera (480x272), sin recortarla a 16:9
    ponerOpcion("ppsspp_cropto16x9", "disabled");
    ponerOpcion("ppsspp_fast_memory", "enabled");
    ponerOpcion("ppsspp_ignore_bad_memory_access", "enabled");
    ponerOpcion("ppsspp_language", "Automatic");
    ponerOpcion("ppsspp_button_preference", "Cross");
    ponerOpcion("ppsspp_texture_anisotropic_filtering", "16x");
    ponerOpcion("ppsspp_texture_filtering", "Auto");
    ponerOpcion("ppsspp_texture_scaling_level", "disabled");
    ponerOpcion("ppsspp_skip_buffer_effects", "disabled");
    ponerOpcion("ppsspp_skip_gpu_readbacks", "disabled");
    ponerOpcion("ppsspp_frameskip", "disabled");
    ponerOpcion("ppsspp_auto_frameskip", "disabled");
    ponerOpcion("ppsspp_frame_duplication", "enabled");
    ponerOpcion("ppsspp_detect_vsync_swap_interval", "disabled");
    ponerOpcion("ppsspp_enable_wlan", "disabled");
    ponerOpcion("ppsspp_enable_builtin_pro_ad_hoc_server", "disabled");
}

/// Las letras y los datos que PPSSPP busca en su carpeta del sistema van dentro de la app, que cambia de sitio con cada
/// actualización: el enlace se rehace al abrir un juego.
static void enlazarDatosPPSSPP(void) {
    NSString *datos = [NSBundle.mainBundle pathForResource:@"PPSSPP" ofType:nil];
    NSString *enlace = [@(rutaSistema) stringByAppendingPathComponent:@"PPSSPP"];
    if (!datos) {
        EmuLog("PSP: faltan los datos del motor");
        return;
    }
    NSFileManager *archivos = NSFileManager.defaultManager;
    [archivos createDirectoryAtPath:@(rutaSistema) withIntermediateDirectories:YES attributes:nil error:nil];
    [archivos removeItemAtPath:enlace error:nil];
    NSError *error = nil;
    if (![archivos createSymbolicLinkAtPath:enlace withDestinationPath:datos error:&error])
        EmuLog("PSP: no se pudieron enlazar los datos (%s)", error.localizedDescription.UTF8String);
}

static void registroNucleo(enum retro_log_level nivel, const char *fmt, ...) {
    if (nivel < RETRO_LOG_INFO) return;
    va_list args;
    va_start(args, fmt);
    EmuLogV(fmt, args);
    va_end(args);
}

// MARK: - Micrófono

struct retro_microphone {
    unsigned hz;
};
// Solo hay uno: el del iPhone
static retro_microphone_t elMicro;
// El juego lo quiere encendido
static atomic_bool microPedido;

static void microCambiado(void);

static retro_microphone_t *microAbrir(const retro_microphone_params_t *p) {
    elMicro.hz = p && p->rate ? p->rate : 44100;
    EmuMicroFrecuencia(elMicro.hz);
    return &elMicro;
}

static bool microPoner(retro_microphone_t *micro, bool encendido) {
    if (!micro) return false;
    if (atomic_exchange(&microPedido, encendido) != encendido) microCambiado();
    return true;
}

static void microCerrar(retro_microphone_t *micro) {
    microPoner(micro, false);
}

static bool microDatos(const retro_microphone_t *micro, retro_microphone_params_t *p) {
    if (!micro || !p) return false;
    p->rate = micro->hz;
    return true;
}

static bool microEncendido(const retro_microphone_t *micro) {
    return micro && atomic_load(&microPedido);
}

static int microLeer(retro_microphone_t *micro, int16_t *muestras, size_t n) {
    if (!microEncendido(micro) || !muestras) return -1;
    EmuMicroSacar(muestras, n);
    return (int)n;
}

// MARK: - Entorno

static bool entorno(unsigned cmd, void *data) {
    switch (cmd) {
    case RETRO_ENVIRONMENT_GET_SYSTEM_DIRECTORY:
    case RETRO_ENVIRONMENT_GET_CORE_ASSETS_DIRECTORY:
        *(const char **)data = rutaSistema;
        return true;
    case RETRO_ENVIRONMENT_GET_SAVE_DIRECTORY:
        *(const char **)data = rutaPartidas;
        return true;
    case RETRO_ENVIRONMENT_SET_PIXEL_FORMAT: {
        enum retro_pixel_format f = *(const enum retro_pixel_format *)data;
        if (f != RETRO_PIXEL_FORMAT_XRGB8888 && f != RETRO_PIXEL_FORMAT_RGB565) return false;
        formatoPixel = f;
        return true;
    }
    case RETRO_ENVIRONMENT_GET_VARIABLE: {
        struct retro_variable *v = data;
        v->value = leerOpcion(v->key);
        return v->value != NULL;
    }
    case RETRO_ENVIRONMENT_GET_VARIABLE_UPDATE:
        *(bool *)data = opcionesNuevas;
        opcionesNuevas = false;
        return true;
    case RETRO_ENVIRONMENT_SET_VARIABLES:
    case RETRO_ENVIRONMENT_SET_CORE_OPTIONS:
    case RETRO_ENVIRONMENT_SET_CORE_OPTIONS_INTL:
    case RETRO_ENVIRONMENT_SET_CORE_OPTIONS_V2:
    case RETRO_ENVIRONMENT_SET_CORE_OPTIONS_V2_INTL:
    case RETRO_ENVIRONMENT_SET_CORE_OPTIONS_DISPLAY:
    case RETRO_ENVIRONMENT_SET_CORE_OPTIONS_UPDATE_DISPLAY_CALLBACK:
        // Las opciones las decide la app (prepararOpcionesAzahar)
        return true;
    case RETRO_ENVIRONMENT_GET_CORE_OPTIONS_VERSION:
        *(unsigned *)data = 2;
        return true;
    case RETRO_ENVIRONMENT_GET_LOG_INTERFACE:
        ((struct retro_log_callback *)data)->log = registroNucleo;
        return true;
    case RETRO_ENVIRONMENT_SET_MESSAGE:
        EmuLog("Mensaje del núcleo: %s", ((const struct retro_message *)data)->msg);
        return true;
    case RETRO_ENVIRONMENT_SET_MESSAGE_EXT:
        EmuLog("Mensaje del núcleo: %s", ((const struct retro_message_ext *)data)->msg);
        return true;
    case RETRO_ENVIRONMENT_GET_MESSAGE_INTERFACE_VERSION:
        *(unsigned *)data = 1;
        return true;
    case RETRO_ENVIRONMENT_SET_HW_RENDER: {
        struct retro_hw_render_callback *cb = data;
        EmuLog("El núcleo pide dibujar con la GPU (tipo %d)", (int)cb->context_type);
        if (graficosActuales != EmuGraficosVulkan || cb->context_type != RETRO_HW_CONTEXT_VULKAN) return false;
        renderGPU = *cb;
        gpuPedida = true;
        return true;
    }
    case RETRO_ENVIRONMENT_GET_PREFERRED_HW_RENDER:
        *(unsigned *)data = graficosActuales == EmuGraficosVulkan ? RETRO_HW_CONTEXT_VULKAN : RETRO_HW_CONTEXT_NONE;
        return true;
    case RETRO_ENVIRONMENT_SET_HW_RENDER_CONTEXT_NEGOTIATION_INTERFACE:
        negociacionVulkan = data;
        return true;
    case RETRO_ENVIRONMENT_GET_HW_RENDER_CONTEXT_NEGOTIATION_INTERFACE_SUPPORT: {
        struct retro_hw_render_context_negotiation_interface *i = data;
        if (i->interface_type != RETRO_HW_RENDER_CONTEXT_NEGOTIATION_INTERFACE_VULKAN) return false;
        i->interface_version = 1;
        return true;
    }
    case RETRO_ENVIRONMENT_GET_HW_RENDER_INTERFACE:
        if (!interfazVulkan) return false;
        *(const void **)data = interfazVulkan;
        return true;
    case RETRO_ENVIRONMENT_GET_MICROPHONE_INTERFACE:
        *(struct retro_microphone_interface *)data = (struct retro_microphone_interface){
            .interface_version = RETRO_MICROPHONE_INTERFACE_VERSION,
            .open_mic = microAbrir,
            .close_mic = microCerrar,
            .get_params = microDatos,
            .set_mic_state = microPoner,
            .get_mic_state = microEncendido,
            .read_mic = microLeer,
        };
        return true;
    case RETRO_ENVIRONMENT_SET_NETPACKET_INTERFACE:
        if (consolaActual != EmuConsolaDS) return false;
        EmuSalaInterfaz((const struct retro_netpacket_callback *)data);
        return true;
    case RETRO_ENVIRONMENT_GET_JIT_CAPABLE:
        // Apple no deja generar código en las apps de la App Store
        *(bool *)data = false;
        return true;
    case RETRO_ENVIRONMENT_GET_INPUT_BITMASKS:
        return true;
    case RETRO_ENVIRONMENT_GET_LANGUAGE:
        *(unsigned *)data = idiomaRetro();
        return true;
    case RETRO_ENVIRONMENT_SET_SYSTEM_AV_INFO:
        infoAV = *(const struct retro_system_av_info *)data;
        return true;
    case RETRO_ENVIRONMENT_SET_GEOMETRY:
        infoAV.geometry = *(const struct retro_game_geometry *)data;
        return true;
    case RETRO_ENVIRONMENT_GET_CAN_DUPE:
        *(bool *)data = true;
        return true;
    case RETRO_ENVIRONMENT_GET_AUDIO_VIDEO_ENABLE:
        if (data) *(int *)data = 3;
        return true;
    case RETRO_ENVIRONMENT_GET_FASTFORWARDING:
        *(bool *)data = false;
        return true;
    case RETRO_ENVIRONMENT_GET_USERNAME:
        *(const char **)data = nombreUsuario;
        return true;
    case RETRO_ENVIRONMENT_SET_MEMORY_MAPS:
        if (consolaActual == EmuConsolaDS) LogrosMapa((const struct retro_memory_map *)data);
        return true;
    case RETRO_ENVIRONMENT_SET_SUPPORT_NO_GAME:
    case RETRO_ENVIRONMENT_SET_PERFORMANCE_LEVEL:
    case RETRO_ENVIRONMENT_SET_INPUT_DESCRIPTORS:
    case RETRO_ENVIRONMENT_SET_CONTROLLER_INFO:
    case RETRO_ENVIRONMENT_SET_SERIALIZATION_QUIRKS:
    case RETRO_ENVIRONMENT_SET_SUBSYSTEM_INFO:
    case RETRO_ENVIRONMENT_SET_CONTENT_INFO_OVERRIDE:
        return true;
    default:
        return false;
    }
}

// MARK: - Imagen

static uint64_t ticksPorSegundo;

static int64_t ticksANanos(uint64_t ticks) { return (int64_t)((double)ticks * 1e9 / (double)ticksPorSegundo); }
static uint64_t nanosATicks(int64_t nanos) { return (uint64_t)((double)nanos * (double)ticksPorSegundo / 1e9); }
static uint64_t inicioMedida;
static unsigned marcosMedidos;
static os_unfair_lock cerrojoImagen = OS_UNFAIR_LOCK_INIT;
static CGImageRef imagenPendiente;
// La última imagen del juego (para la foto de cada momento de rebobinar)
static CGImageRef ultimaImagen;
static atomic_bool envioPendiente;
// Lo mismo sin filtros, y la memoria del juego en ese momento, para «Traducir juego»
static CFDataRef marcoCrudo;
static unsigned marcoAncho, marcoAlto;
static size_t marcoPaso;
static CFDataRef copiaMemoria;
static atomic_bool conMemoria;

static void olvidarMarco(void) {
    os_unfair_lock_lock(&cerrojoImagen);
    if (marcoCrudo) CFRelease(marcoCrudo);
    marcoCrudo = NULL;
    if (copiaMemoria) CFRelease(copiaMemoria);
    copiaMemoria = NULL;
    os_unfair_lock_unlock(&cerrojoImagen);
}

/// En el hilo del núcleo, con cada imagen.
static void recordarMarco(CFDataRef datos, unsigned ancho, unsigned alto, size_t paso) {
    CFDataRef memoria = NULL;
    if (atomic_load(&conMemoria) && nucleo.get_memory_data && nucleo.get_memory_size) {
        const void *sitio = nucleo.get_memory_data(RETRO_MEMORY_SYSTEM_RAM);
        size_t tam = nucleo.get_memory_size(RETRO_MEMORY_SYSTEM_RAM);
        if (sitio && tam) memoria = CFDataCreate(NULL, sitio, (CFIndex)tam);
    }
    CFRetain(datos);
    os_unfair_lock_lock(&cerrojoImagen);
    CFDataRef viejo = marcoCrudo, vieja = copiaMemoria;
    marcoCrudo = datos;
    marcoAncho = ancho;
    marcoAlto = alto;
    marcoPaso = paso;
    copiaMemoria = memoria;
    os_unfair_lock_unlock(&cerrojoImagen);
    if (viejo) CFRelease(viejo);
    if (vieja) CFRelease(vieja);
}

static void contarMarco(void) {
    marcosMedidos++;
    uint64_t ahora = mach_absolute_time();
    if (inicioMedida == 0) inicioMedida = ahora;
    if (ahora - inicioMedida >= ticksPorSegundo) {
        double ips = marcosMedidos * (double)ticksPorSegundo / (double)(ahora - inicioMedida);
        marcosMedidos = 0;
        inicioMedida = ahora;
        dispatch_async(dispatch_get_main_queue(), ^{
            if (instancia.alMedir) instancia.alMedir(ips);
        });
    }
}

/// «Mejorar los dibujos» de la DS. Cada pantalla se redibuja en un hilo.
static CFDataRef redibujarMarcoDS(CFDataRef original, unsigned *ancho, unsigned *alto, size_t *paso) {
    unsigned escala = *ancho / 256;
    if (escala < 1 || escala > 4 || *ancho != 256 * escala || *alto != 384 * escala) return NULL;
    // Los juegos con 3D en las dos pantallas salen sin ampliar aunque se haya elegido más calidad
    unsigned nueva = escala == 1 ? 3 : escala;
    size_t pasoNuevo = (size_t)256 * nueva * 4;
    CFIndex tam = (CFIndex)(pasoNuevo * 384 * nueva);
    CFMutableDataRef nuevos = CFDataCreateMutable(NULL, tam);
    if (!nuevos) return NULL;
    CFDataSetLength(nuevos, tam);
    const uint32_t *origen = (const uint32_t *)CFDataGetBytePtr(original);
    uint32_t *destino = (uint32_t *)CFDataGetMutableBytePtr(nuevos);
    size_t pasoOrigen = *paso / 4;
    dispatch_apply(2, DISPATCH_APPLY_AUTO, ^(size_t pantalla) {
        EmuFiltroDibujosDS((unsigned)pantalla, origen, escala, pasoOrigen, destino, nueva, pasoNuevo / 4);
    });
    *ancho = 256 * nueva;
    *alto = 384 * nueva;
    *paso = pasoNuevo;
    return nuevos;
}

/// Amplía la imagen con el filtro elegido. Devuelve los datos nuevos (y cambia las medidas) o NULL si no hay filtro.
static CFDataRef filtrarMarco(CFDataRef original, unsigned *ancho, unsigned *alto, size_t *paso) {
    EmuFiltroTipo tipo = (EmuFiltroTipo)atomic_load(&filtroActual);
    if (tipo == EmuFiltroTipoDibujos) return consolaActual == EmuConsolaDS ? redibujarMarcoDS(original, ancho, alto, paso) : NULL;
    unsigned veces = EmuFiltroEscala(tipo);
    if (veces == 1 || usaGPU(consolaActual)) return NULL;
    // Con el 3D en HD la imagen de la DS ya viene ampliada
    if (consolaActual == EmuConsolaDS && *ancho > 256) return NULL;
    size_t pasoNuevo = (size_t)*ancho * veces * 4;
    CFIndex tam = (CFIndex)(pasoNuevo * *alto * veces);
    CFMutableDataRef nuevos = CFDataCreateMutable(NULL, tam);
    if (!nuevos) return NULL;
    CFDataSetLength(nuevos, tam);
    // En la DS las dos pantallas van en la misma imagen, una encima de otra
    unsigned franja = consolaActual == EmuConsolaDS ? *alto / 2 : *alto;
    EmuFiltroAplicar(tipo, (const uint32_t *)CFDataGetBytePtr(original), *ancho, *alto, *paso / 4, franja,
                     (uint32_t *)CFDataGetMutableBytePtr(nuevos), pasoNuevo / 4);
    *ancho *= veces;
    *alto *= veces;
    *paso = pasoNuevo;
    return nuevos;
}

static void enviarMarcoSoftware(const void *data, unsigned ancho, unsigned alto, size_t paso) {
    CFDataRef datos = NULL;
    if (formatoPixel == RETRO_PIXEL_FORMAT_XRGB8888) {
        datos = CFDataCreate(NULL, data, (CFIndex)(paso * alto));
    } else if (formatoPixel == RETRO_PIXEL_FORMAT_RGB565) {
        // Se pasa a 32 bits (CoreGraphics no lee 5-6-5)
        size_t pasoNuevo = (size_t)ancho * 4;
        CFMutableDataRef nuevos = CFDataCreateMutable(NULL, (CFIndex)(pasoNuevo * alto));
        CFDataSetLength(nuevos, (CFIndex)(pasoNuevo * alto));
        uint32_t *destino = (uint32_t *)CFDataGetMutableBytePtr(nuevos);
        for (unsigned y = 0; y < alto; y++) {
            const uint16_t *fila = (const uint16_t *)((const uint8_t *)data + y * paso);
            for (unsigned x = 0; x < ancho; x++) {
                uint16_t p = fila[x];
                uint32_t r = (p >> 11) & 0x1F, g = (p >> 5) & 0x3F, b = p & 0x1F;
                destino[y * ancho + x] = ((r << 3 | r >> 2) << 16) | ((g << 2 | g >> 4) << 8) | (b << 3 | b >> 2);
            }
        }
        datos = nuevos;
        paso = pasoNuevo;
    }
    if (!datos) return;
    recordarMarco(datos, ancho, alto, paso);
    CFDataRef filtrados = filtrarMarco(datos, &ancho, &alto, &paso);
    if (filtrados) {
        CFRelease(datos);
        datos = filtrados;
    }
    CGDataProviderRef proveedor = CGDataProviderCreateWithCFData(datos);
    CGColorSpaceRef espacio = CGColorSpaceCreateWithName(kCGColorSpaceSRGB);
    CGImageRef imagen = CGImageCreate(ancho, alto, 8, 32, paso, espacio,
                                      kCGBitmapByteOrder32Little | (CGBitmapInfo)kCGImageAlphaNoneSkipFirst,
                                      proveedor, NULL, false, kCGRenderingIntentDefault);
    CGColorSpaceRelease(espacio);
    CGDataProviderRelease(proveedor);
    CFRelease(datos);
    if (!imagen) return;

    os_unfair_lock_lock(&cerrojoImagen);
    if (imagenPendiente) CGImageRelease(imagenPendiente);
    imagenPendiente = imagen;
    if (ultimaImagen) CGImageRelease(ultimaImagen);
    ultimaImagen = CGImageRetain(imagen);
    os_unfair_lock_unlock(&cerrojoImagen);

    // Solo un envío en cola: si el hilo principal va lento, se salta marcos en vez de acumularlos
    if (atomic_exchange(&envioPendiente, true)) return;
    dispatch_async(dispatch_get_main_queue(), ^{
        atomic_store(&envioPendiente, false);
        os_unfair_lock_lock(&cerrojoImagen);
        CGImageRef img = imagenPendiente;
        imagenPendiente = NULL;
        os_unfair_lock_unlock(&cerrojoImagen);
        if (!img) return;
        if (instancia.alMarcoSoftware) instancia.alMarcoSoftware(img);
        CGImageRelease(img);
    });
}

static void video(const void *data, unsigned ancho, unsigned alto, size_t paso) {
    // Acelerado: el juego va más rápido pero solo se enseñan unas 60 imágenes por segundo
    // (la pantalla no puede mostrar más y se frenaría)
    if (atomic_load(&acelerado)) {
        uint64_t ahora = mach_absolute_time();
        if (ahora - ultimaMostrada < ticksPorSegundo / 66) {
            if (data) contarMarco();
            return;
        }
        ultimaMostrada = ahora;
    }
    if (data == RETRO_HW_FRAME_BUFFER_VALID) {
        ultimoAncho = ancho;
        ultimoAlto = alto;
        EmuVulkanPresent(true, ancho, alto);
        contarMarco();
        return;
    }
    if (!data) {
        // Marco repetido
        if (interfazVulkan && ultimoAncho) EmuVulkanPresent(false, ultimoAncho, ultimoAlto);
        return;
    }
    enviarMarcoSoftware(data, ancho, alto, paso);
    contarMarco();
}

// MARK: - Sonido

static size_t audioLote(const int16_t *datos, size_t marcos) {
    if (!atomic_load(&acelerado)) EmuSonidoMeter(datos, marcos);
    return marcos;
}

static void audioMuestra(int16_t izq, int16_t der) {
    int16_t d[2] = {izq, der};
    audioLote(d, 1);
}

// MARK: - Mandos

// El motor de DS abre y cierra la tapa con L2 + Y
static const unsigned botonesTapa = 1u << RETRO_DEVICE_ID_JOYPAD_L2 | 1u << RETRO_DEVICE_ID_JOYPAD_Y;

static void sondearEntrada(void) {
    tapaAhora = atomic_exchange(&tapaPedida, false);
}

static int16_t estadoEntrada(unsigned puerto, unsigned dispositivo, unsigned indice, unsigned id) {
    if (puerto != 0) return 0;
    switch (dispositivo) {
    case RETRO_DEVICE_JOYPAD: {
        unsigned b = atomic_load(&botones) | (tapaAhora ? botonesTapa : 0);
        if (id == RETRO_DEVICE_ID_JOYPAD_MASK) return (int16_t)b;
        return (int16_t)((b >> id) & 1);
    }
    case RETRO_DEVICE_ANALOG:
        if (indice == RETRO_DEVICE_INDEX_ANALOG_LEFT)
            return id == RETRO_DEVICE_ID_ANALOG_X ? atomic_load(&palancaX) : atomic_load(&palancaY);
        if (indice == RETRO_DEVICE_INDEX_ANALOG_RIGHT)
            return id == RETRO_DEVICE_ID_ANALOG_X ? atomic_load(&derechaX) : atomic_load(&derechaY);
        return 0;
    case RETRO_DEVICE_POINTER:
        if (indice != 0) return 0;
        if (id == RETRO_DEVICE_ID_POINTER_X) return atomic_load(&tactilX);
        if (id == RETRO_DEVICE_ID_POINTER_Y) return atomic_load(&tactilY);
        if (id == RETRO_DEVICE_ID_POINTER_PRESSED) return atomic_load(&tactilPulsado) ? 1 : 0;
        return 0;
    default:
        return 0;
    }
}

// MARK: - Clase

@implementation EmuMarco
- (instancetype)initConPixeles:(NSData *)pixeles ancho:(NSInteger)ancho alto:(NSInteger)alto paso:(NSInteger)paso {
    if ((self = [super init])) {
        _pixeles = pixeles;
        _ancho = ancho;
        _alto = alto;
        _paso = paso;
    }
    return self;
}
@end

@interface EmuMomento ()
@property (nonatomic, strong) NSData *datos;
/// Los de PSP van comprimidos: sin eso no cabrían más que dos o tres
@property (nonatomic) BOOL comprimido;
/// Por dónde iban los logros a medias
@property (nonatomic, strong) NSData *logros;
@end

@implementation EmuMomento {
    CGImageRef _imagen;
}

- (instancetype)initConDatos:(NSData *)datos imagen:(CGImageRef)imagen {
    if ((self = [super init])) {
        _datos = datos;
        _fecha = [NSDate date];
        _imagen = imagen ? CGImageRetain(imagen) : NULL;
    }
    return self;
}

- (CGImageRef)imagen {
    return _imagen;
}

- (void)dealloc {
    if (_imagen) CGImageRelease(_imagen);
}

@end

@interface EmuCore ()
@property (nonatomic, readwrite) BOOL enMarcha;
- (void)revisarSonido;
@end

static void microCambiado(void) {
    [instancia revisarSonido];
}

@implementation EmuCore {
    NSThread *_hilo;
    CAMetalLayer *_capa;
    NSString *_ruta;
    NSInteger _escala;
    void (^_alCerrar)(void);
    // Guardar o cargar un momento: lo hace el hilo del núcleo entre dos vueltas
    NSLock *_cerrojoEstado;
    NSString *_rutaPendiente;
    BOOL _pendienteEsGuardar;
    void (^_alAcabarEstado)(BOOL);
    NSString *_rutaAlSalir;
    // Lo que se guarda dentro del juego: su archivo y lo último que se escribió en él. Solo en el hilo del núcleo
    NSString *_rutaMemoria;
    NSData *_memoriaEscrita;
    NSData *_relojEscrito;
    // Rebobinar: momentos en memoria, del más antiguo al más reciente
    NSMutableArray<EmuMomento *> *_momentos;
    EmuMomento *_momentoPendiente;
    void (^_alRebobinar)(BOOL);
    // PSP: el momento se copia aquí y se comprime en otra cola, para no parar el juego
    NSMutableData *_brutoRebobinar;
    dispatch_queue_t _colaRebobinar;
    atomic_bool _comprimiendo;
    // Cambia al volver atrás o abrir otro juego: lo que se estuviera comprimiendo ya no vale
    NSUInteger _tandaRebobinar;
    // Vueltas del juego abierto, y en cuál se guardó el último momento y dónde. Solo en el hilo del núcleo
    uint64_t _vueltasJuego;
    uint64_t _vueltaGuardada;
    NSString *_rutaGuardada;
    // Las que faltan para que el motor admita trucos
    unsigned _vueltasTrucos;
    // Trucos: se ponen en el hilo del núcleo
    NSArray<NSString *> *_trucos;
    BOOL _trucosCambiados;
    BOOL _reinicioPedido;
    NSDictionary<NSString *, NSString *> *_opcionesPartida;
    // Cambiadas con el juego abierto: se ponen en el hilo del núcleo
    NSDictionary<NSString *, NSString *> *_opcionesPendientes;
    AVAudioEngine *_motorAudio;
    AVAudioSourceNode *_nodoAudio;
    // Todo lo del sonido y el micrófono se toca en esta cola
    dispatch_queue_t _colaSonido;
    AVAudioEngine *_motorMicro;
    double _frecuenciaSonido;
    // Una llamada cortó el sonido: hay que arrancar el motor de nuevo aunque diga que sigue en marcha
    BOOL _sonidoCortado;
    // iOS reinició su servicio de sonido: el motor de antes ya no vale
    BOOL _motorCaducado;
    BOOL _reintentoPuesto;
    // Pulsación mínima de 90 ms (plan §1.4)
    uint64_t _momentoPulsado[16];
    NSUInteger _turno[16];
    // Lo mismo para el dedo en la pantalla táctil
    BOOL _dedoPuesto;
    uint64_t _momentoTactil;
    NSUInteger _turnoTactil;
}

+ (EmuCore *)shared {
    static dispatch_once_t once;
    dispatch_once(&once, ^{
        instancia = [[EmuCore alloc] init];
        instancia.retrasoSonido = 0.2;
        instancia.rebobinarCada = 10;
        instancia.rebobinarDuracion = 60;
        mach_timebase_info_data_t base;
        mach_timebase_info(&base);
        ticksPorSegundo = (uint64_t)(1e9 * base.denom / base.numer);
        [instancia vigilarSonido];
    });
    return instancia;
}

// MARK: Abrir y cerrar

- (void)abrirJuego:(NSString *)ruta capa:(CAMetalLayer *)capa graficos:(EmuGraficos)graficos escala:(NSInteger)escala {
    [self abrirJuego:ruta consola:EmuConsola3DS capa:capa graficos:graficos escala:escala];
}

- (void)abrirJuego:(NSString *)ruta consola:(EmuConsola)consola capa:(CAMetalLayer *)capa
          graficos:(EmuGraficos)graficos escala:(NSInteger)escala {
    if (self.enMarcha) {
        EmuLog("Ya hay un juego en marcha");
        return;
    }
    _ruta = [ruta copy];
    _capa = capa;
    _escala = escala;
    consolaActual = consola;
    graficosActuales = usaGPU(consola) ? graficos : EmuGraficosSoftware;
    _opcionesPartida = [self.opcionesExtra copy];
    NSString *nombre = self.nombreJugador.length ? self.nombreJugador : @"emusoto";
    strlcpy(nombreUsuario, nombre.UTF8String, sizeof(nombreUsuario));
    [[self cerrojo] lock];
    _momentos = [NSMutableArray array];
    _tandaRebobinar++;
    _momentoPendiente = nil;
    _alRebobinar = nil;
    _trucos = nil;
    _trucosCambiados = NO;
    _reinicioPedido = NO;
    _opcionesPendientes = nil;
    [_cerrojoEstado unlock];
    os_unfair_lock_lock(&cerrojoImagen);
    if (ultimaImagen) CGImageRelease(ultimaImagen);
    ultimaImagen = NULL;
    os_unfair_lock_unlock(&cerrojoImagen);
    olvidarMarco();
    _vueltasJuego = 0;
    _vueltasTrucos = 0;
    _rutaGuardada = nil;
    atomic_store(&parar, false);
    atomic_store(&pausado, false);
    atomic_store(&botones, 0);
    atomic_store(&acelerado, false);
    atomic_store(&tactilPulsado, false);
    atomic_store(&tapaPedida, false);
    atomic_store(&microPedido, false);
    self.enMarcha = YES;
    _hilo = [[NSThread alloc] initWithTarget:self selector:@selector(bucle) object:nil];
    _hilo.name = @"emusoto.nucleo";
    _hilo.qualityOfService = NSQualityOfServiceUserInteractive;
    _hilo.stackSize = 16 * 1024 * 1024;
    [_hilo start];
}

- (void)cerrarYDespues:(void (^)(void))hecho {
    if (!self.enMarcha) {
        if (hecho) hecho();
        return;
    }
    // Sin esperar aquí: MoltenVK a veces necesita el hilo principal mientras se cierra
    _alCerrar = [hecho copy];
    atomic_store(&pausado, false);
    atomic_store(&parar, true);
}

- (void)acelerar:(BOOL)rapido {
    atomic_store(&acelerado, rapido);
}

- (void)setVelocidadRapida:(double)veces {
    atomic_store(&velocidad, veces);
}

- (double)velocidadRapida {
    return atomic_load(&velocidad);
}

- (void)setFiltro:(EmuFiltro)filtro {
    atomic_store(&filtroActual, (int)filtro);
}

- (EmuFiltro)filtro {
    return (EmuFiltro)atomic_load(&filtroActual);
}

- (void)setVolumen:(float)volumen {
    atomic_store(&volumenActual, fmaxf(0, fminf(1, volumen)));
}

- (float)volumen {
    return atomic_load(&volumenActual);
}

- (void)reiniciar {
    [[self cerrojo] lock];
    _reinicioPedido = YES;
    [_cerrojoEstado unlock];
}

- (void)pausar:(BOOL)pausa {
    atomic_store(&pausado, pausa);
    [self revisarSonido];
}

- (void)appVisible:(BOOL)visible {
    atomic_store(&appOculta, !visible);
}

- (void)fallar:(NSString *)mensaje {
    EmuLog("ERROR: %s", mensaje.UTF8String);
    dispatch_async(dispatch_get_main_queue(), ^{
        if (self.alFallar) self.alFallar(mensaje);
    });
}

static BOOL cargarSimbolos(void) {
#define SIMBOLO(campo, nombre)                                \
    nucleo.campo = (__typeof__(nucleo.campo))dlsym(bibliotecaNucleo, nombre); \
    if (!nucleo.campo) {                                      \
        EmuLog("Falta la función %s en el núcleo", nombre);   \
        return NO;                                            \
    }
    SIMBOLO(init, "retro_init")
    SIMBOLO(deinit, "retro_deinit")
    SIMBOLO(get_system_info, "retro_get_system_info")
    SIMBOLO(get_system_av_info, "retro_get_system_av_info")
    SIMBOLO(set_environment, "retro_set_environment")
    SIMBOLO(set_video_refresh, "retro_set_video_refresh")
    SIMBOLO(set_audio_sample, "retro_set_audio_sample")
    SIMBOLO(set_audio_sample_batch, "retro_set_audio_sample_batch")
    SIMBOLO(set_input_poll, "retro_set_input_poll")
    SIMBOLO(set_input_state, "retro_set_input_state")
    SIMBOLO(run, "retro_run")
    SIMBOLO(load_game, "retro_load_game")
    SIMBOLO(unload_game, "retro_unload_game")
#undef SIMBOLO
    nucleo.reset = (__typeof__(nucleo.reset))dlsym(bibliotecaNucleo, "retro_reset");
    nucleo.serialize_size = (__typeof__(nucleo.serialize_size))dlsym(bibliotecaNucleo, "retro_serialize_size");
    nucleo.serialize = (__typeof__(nucleo.serialize))dlsym(bibliotecaNucleo, "retro_serialize");
    nucleo.unserialize = (__typeof__(nucleo.unserialize))dlsym(bibliotecaNucleo, "retro_unserialize");
    nucleo.cheat_reset = (__typeof__(nucleo.cheat_reset))dlsym(bibliotecaNucleo, "retro_cheat_reset");
    nucleo.cheat_set = (__typeof__(nucleo.cheat_set))dlsym(bibliotecaNucleo, "retro_cheat_set");
    nucleo.get_memory_data = (__typeof__(nucleo.get_memory_data))dlsym(bibliotecaNucleo, "retro_get_memory_data");
    nucleo.get_memory_size = (__typeof__(nucleo.get_memory_size))dlsym(bibliotecaNucleo, "retro_get_memory_size");
    nucleo.set_controller_port_device =
        (__typeof__(nucleo.set_controller_port_device))dlsym(bibliotecaNucleo, "retro_set_controller_port_device");
    relojAzahar = NULL;
    camaraAzahar = NULL;
    if (consolaActual == EmuConsola3DS) {
        relojAzahar = (EmuRelojSincronizar)dlsym(bibliotecaNucleo, "emusoto_clock_sync");
        camaraAzahar = (__typeof__(camaraAzahar))dlsym(bibliotecaNucleo, "emusoto_camera_image");
        if (!camaraAzahar) EmuLog("El motor de 3DS no tiene la cámara");
        salas3DS.crear = (__typeof__(salas3DS.crear))dlsym(bibliotecaNucleo, "emusoto_room_create");
        salas3DS.entrar = (__typeof__(salas3DS.entrar))dlsym(bibliotecaNucleo, "emusoto_room_join");
        salas3DS.salir = (__typeof__(salas3DS.salir))dlsym(bibliotecaNucleo, "emusoto_room_leave");
        salas3DS.miembros = (__typeof__(salas3DS.miembros))dlsym(bibliotecaNucleo, "emusoto_room_members");
        if (!salas3DS.crear || !salas3DS.entrar || !salas3DS.salir || !salas3DS.miembros) {
            EmuLog("Este motor de 3DS no trae las salas");
            memset(&salas3DS, 0, sizeof(salas3DS));
        }
    }
    return YES;
}

- (BOOL)prepararCarpetas {
    NSFileManager *fm = NSFileManager.defaultManager;
    NSURL *soporte = [[fm URLsForDirectory:NSApplicationSupportDirectory inDomains:NSUserDomainMask].firstObject
        URLByAppendingPathComponent:@"emusoto"];
    NSURL *sistema = [soporte URLByAppendingPathComponent:@"sistema"];
    // Las partidas guardadas van en Archivos → En mi iPhone → emusoto → Partidas, para poder hacer copias.
    // Las que hubiera en la carpeta interna de antes se pasan allí la primera vez.
    NSURL *documentosApp = [fm URLsForDirectory:NSDocumentDirectory inDomains:NSUserDomainMask].firstObject;
    NSURL *partidas = [documentosApp URLByAppendingPathComponent:@"Partidas"];
    NSURL *antiguas = [soporte URLByAppendingPathComponent:@"partidas"];
    if ([fm fileExistsAtPath:antiguas.path] && ![fm fileExistsAtPath:partidas.path]) {
        NSError *error = nil;
        if (![fm moveItemAtURL:antiguas toURL:partidas error:&error])
            NSLog(@"No se pudieron pasar las partidas: %@", error);
    }
    for (NSURL *u in @[ sistema, partidas ]) {
        if (![fm createDirectoryAtURL:u withIntermediateDirectories:YES attributes:nil error:nil]) return NO;
    }
    strlcpy(rutaSistema, sistema.fileSystemRepresentation, sizeof(rutaSistema));
    strlcpy(rutaPartidas, partidas.fileSystemRepresentation, sizeof(rutaPartidas));
    NSURL *documentos = [fm URLsForDirectory:NSDocumentDirectory inDomains:NSUserDomainMask].firstObject;
    EmuLogOpen([documentos URLByAppendingPathComponent:@"registro.txt"].fileSystemRepresentation);
    return YES;
}

- (void)bucle {
    @autoreleasepool {
        if (![self prepararCarpetas]) {
            [self fallar:@"No se pudieron crear las carpetas de la app."];
            [self terminarHilo];
            return;
        }
        UIDevice *d = UIDevice.currentDevice;
        EmuLog("emusoto %s · %s %s · juego: %s · gráficos: %s · escala %ld",
               [NSBundle.mainBundle.infoDictionary[@"CFBundleShortVersionString"] UTF8String], d.systemName.UTF8String,
               d.systemVersion.UTF8String, _ruta.lastPathComponent.UTF8String,
               graficosActuales == EmuGraficosVulkan ? "Vulkan" : "Software", (long)_escala);

        BOOL esDS = consolaActual == EmuConsolaDS;
        BOOL esGBA = consolaActual == EmuConsolaGBA;
        BOOL esPSP = consolaActual == EmuConsolaPSP;
        NSString *nombreNucleo = esDS ? @"melondsds_libretro" : esGBA ? @"mgba_libretro" : esPSP ? @"ppsspp_libretro" : @"azahar_libretro";
        NSString *rutaNucleo = [NSBundle.mainBundle.privateFrameworksPath
            stringByAppendingPathComponent:[NSString stringWithFormat:@"%@.framework/%@", nombreNucleo, nombreNucleo]];
        if (!bibliotecas[consolaActual])
            bibliotecas[consolaActual] = dlopen(rutaNucleo.fileSystemRepresentation, RTLD_NOW | RTLD_LOCAL);
        bibliotecaNucleo = bibliotecas[consolaActual];
        if (!bibliotecaNucleo || !cargarSimbolos()) {
            const char *e = dlerror();
            EmuLog("No se pudo cargar el núcleo: %s", e ? e : "?");
            [self fallar:esDS    ? @"No se pudo cargar el motor de DS."
                         : esGBA ? @"No se pudo cargar el motor de GBA y Game Boy."
                         : esPSP ? @"No se pudo cargar el motor de PSP."
                                 : @"No se pudo cargar el motor de 3DS."];
            [self terminarHilo];
            return;
        }

        if (esDS) prepararOpcionesMelonDS();
        else if (esGBA) prepararOpcionesMGBA();
        else if (esPSP) {
            prepararOpcionesPPSSPP(graficosActuales, _escala);
            enlazarDatosPPSSPP();
        }
        else prepararOpcionesAzahar(graficosActuales, _escala);
        // Lo que ha elegido la persona (idioma, fecha…) va encima
        [_opcionesPartida enumerateKeysAndObjectsUsingBlock:^(NSString *clave, NSString *valor, BOOL *stop) {
            ponerOpcion(clave.UTF8String, valor.UTF8String);
        }];
        formatoPixel = RETRO_PIXEL_FORMAT_0RGB1555;
        opcionesNuevas = false;
        gpuPedida = false;
        negociacionVulkan = NULL;
        interfazVulkan = NULL;
        ultimoAncho = ultimoAlto = 0;
        memset(&renderGPU, 0, sizeof(renderGPU));
        memset(&infoAV, 0, sizeof(infoAV));

        EmuSalaInterfaz(NULL);
        nucleo.set_environment(entorno);
        nucleo.init();
        nucleo.set_video_refresh(video);
        nucleo.set_audio_sample(audioMuestra);
        nucleo.set_audio_sample_batch(audioLote);
        nucleo.set_input_poll(sondearEntrada);
        nucleo.set_input_state(estadoEntrada);

        struct retro_system_info info;
        memset(&info, 0, sizeof(info));
        nucleo.get_system_info(&info);
        EmuLog("Núcleo: %s %s", info.library_name ?: "?", info.library_version ?: "?");

        NSData *contenido = nil;
        struct retro_game_info juego = {_ruta.fileSystemRepresentation, NULL, 0, NULL};
        if (!info.need_fullpath) {
            contenido = [NSData dataWithContentsOfFile:_ruta];
            juego.data = contenido.bytes;
            juego.size = contenido.length;
        }
        if (!nucleo.load_game(&juego)) {
            [self fallar:esDS    ? @"El motor no pudo abrir este juego de DS. Comprueba que el archivo .nds está bien."
                         : esGBA ? @"El motor no pudo abrir este juego. Comprueba que el archivo .gba, .gb o .gbc está bien."
                         : esPSP ? @"El motor no pudo abrir este juego. Comprueba que es de PSP y que el archivo está bien (.iso, .cso, .chd o .pbp)."
                                 : @"El motor no pudo abrir este juego. Comprueba que está descifrado (.3ds o .cci)."];
            nucleo.deinit();
            [self terminarHilo];
            return;
        }
        [self ponerMemoriaPartida];
        [self ponerRelojCartucho];
        if (esDS) EmuLogrosAbrir(_ruta);
        EmuRelojPreparar((const void *)nucleo.run, relojAzahar);
        nucleo.get_system_av_info(&infoAV);
        if (nucleo.set_controller_port_device) nucleo.set_controller_port_device(0, RETRO_DEVICE_JOYPAD);
        EmuLog("Juego cargado: %ux%u a %.2f imágenes/s, sonido a %.0f Hz", infoAV.geometry.base_width,
               infoAV.geometry.base_height, infoAV.timing.fps, infoAV.timing.sample_rate);

        if (gpuPedida) {
            char error[256] = {0};
            interfazVulkan = EmuVulkanCreate((__bridge void *)_capa, negociacionVulkan, error, sizeof(error));
            if (!interfazVulkan) {
                [self fallar:[NSString stringWithFormat:@"No se pudo preparar la imagen rápida (%s). Prueba el modo «Seguro» en Ajustes.", error]];
                nucleo.unload_game();
                nucleo.deinit();
                [self terminarHilo];
                return;
            }
            [self aplicarPantallasPendientes];
            EmuLog("Preparando la GPU del núcleo…");
            if (renderGPU.context_reset) renderGPU.context_reset();
            EmuLog("GPU del núcleo lista");
        }

        pthread_rwlock_wrlock(&cerrojoSala);
        haySala = true;
        pthread_rwlock_unlock(&cerrojoSala);
        [self empezarSonido:infoAV.timing.sample_rate > 0 ? infoAV.timing.sample_rate : 32728];
        dispatch_async(dispatch_get_main_queue(), ^{
            if (self.alEmpezar) self.alEmpezar();
        });
    }

    double ips = infoAV.timing.fps > 1 ? infoAV.timing.fps : 60.0;
    uint64_t periodo = (uint64_t)(ticksPorSegundo / ips);
    EmuRitmoPreparar(ips);
    NSThread *hiloPantalla = [self escucharPantalla];
    uint64_t siguiente = mach_absolute_time();
    inicioMedida = 0;
    marcosMedidos = 0;
    unsigned vueltas = 0;
    unsigned desdeMomento = 0;
    unsigned cadaMomento = 0;
    NSUInteger maxMomentos = 0;

    while (!atomic_load(&parar)) {
        [self atenderEstado];
        [self atenderExtras];
        if (atomic_load(&pausado)) {
            // Al pausar, por si iOS cierra la app
            if (!atomic_load(&enPausa)) [self guardarMemoriaPartida];
            atomic_store(&enPausa, true);
            LogrosPausa();
            usleep(16000);
            siguiente = mach_absolute_time();
            EmuRitmoReiniciar();
            continue;
        }
        atomic_store(&enPausa, false);
        const bool conPantalla = !atomic_load(&acelerado);
        if (conPantalla) {
            // A la velocidad de la consola, cada fotograma empieza con un refresco de la pantalla
            uint64_t empieza = nanosATicks(EmuRitmoSiguiente(ticksANanos(mach_absolute_time())));
            if (empieza > mach_absolute_time()) mach_wait_until(empieza);
        } else {
            EmuRitmoReiniciar();
        }
        @autoreleasepool {
            EmuSalaVuelta();
            nucleo.run();
            _vueltasJuego++;
            _vueltasTrucos++;
            LogrosVuelta();
            EmuRelojVuelta();
        }
        if (vueltas++ == 0) EmuLog("Primera vuelta del núcleo hecha");
        // Cada 3 segundos se mira si el juego ha guardado algo
        if (vueltas % (unsigned)(ips * 3) == 0) [self guardarMemoriaPartida];
        // Rebobinar: cada cuánto y cuánto tiempo se elige en Ajustes (como en Android)
        if (self.rebobinarActivo && consolaActual != EmuConsola3DS && nucleo.serialize_size && !LogrosDuros()) {
            if (cadaMomento == 0) {
                size_t tam = nucleo.serialize_size();
                const BOOL esPSP = consolaActual == EmuConsolaPSP;
                // Copiar la memoria de la PSP se puede notar: como mucho cada 15 segundos, igual que en Android
                unsigned segundos = (unsigned)MAX(esPSP ? 15 : 1, MIN(self.rebobinarCada, 60));
                cadaMomento = (unsigned)(ips * segundos);
                maxMomentos = (NSUInteger)MAX(1, self.rebobinarDuracion / (NSInteger)segundos);
                if (tam == 0 || tam > (esPSP ? 128 : 24) * 1024 * 1024) cadaMomento = UINT_MAX;
                EmuLog("Rebobinar: %lu momentos de %zu bytes, uno cada %u s", (unsigned long)maxMomentos, tam, segundos);
            }
            if (cadaMomento != UINT_MAX && ++desdeMomento >= cadaMomento) {
                desdeMomento = 0;
                [self guardarMomentoRebobinar:maxMomentos];
            }
        }
        uint64_t ahora = mach_absolute_time();
        if (conPantalla) {
            siguiente = ahora;
            continue;
        }
        // Acelerado, con el reloj
        double veces = atomic_load(&velocidad);
        uint64_t espera = veces > 0 ? (uint64_t)((double)periodo / veces) : 0;
        siguiente += espera;
        if (espera == 0) {
            siguiente = ahora;
        } else if (siguiente > ahora) {
            mach_wait_until(siguiente);
        } else if (ahora - siguiente > periodo * 4) {
            // Si el juego va lento no se acumula retraso
            siguiente = ahora;
        }
    }

    [hiloPantalla cancel];
    @autoreleasepool {
        EmuLog("Cerrando el juego…");
        [self pararSonido];
        [self cerrarSala];
        [self atenderEstado];
        // Guardado automático al salir (ranura «Rápida»)
        NSString *alSalir = nil;
        [_cerrojoEstado lock];
        alSalir = _rutaAlSalir;
        _rutaAlSalir = nil;
        [_cerrojoEstado unlock];
        if (alSalir) [self guardarYa:alSalir];
        EmuLogrosCerrar();
        [self guardarMemoriaPartida];
        // PPSSPP suelta la GPU antes de cerrar el juego, como lo hace RetroArch; Azahar, después
        const bool gpuAntes = consolaActual == EmuConsolaPSP;
        if (gpuAntes && gpuPedida && renderGPU.context_destroy) renderGPU.context_destroy();
        nucleo.unload_game();
        if (!gpuAntes && gpuPedida && renderGPU.context_destroy) renderGPU.context_destroy();
        if (interfazVulkan) EmuVulkanDestroy();
        interfazVulkan = NULL;
        nucleo.deinit();
        EmuLog("Juego cerrado");
        [self terminarHilo];
    }
}

// MARK: Jugar juntos

- (NSInteger)crearSala:(NSString *)nombre {
    pthread_rwlock_rdlock(&cerrojoSala);
    int resultado = LOCAL_ROOM_NOT_READY;
    if (haySala && consolaActual == EmuConsolaDS) {
        uint8_t mac[6];
        macDS(mac, NULL);
        resultado = local_room_create(nombre.UTF8String, mac, LOCAL_ROOM_PORT);
    } else if (haySala && consolaActual == EmuConsola3DS && salas3DS.crear) {
        resultado = salas3DS.crear(nombre.UTF8String, 24872, 8);
    }
    pthread_rwlock_unlock(&cerrojoSala);
    EmuLog("Crear sala: %d", resultado);
    return resultado;
}

- (NSInteger)entrarEnSala:(NSString *)direccion nombre:(NSString *)nombre {
    pthread_rwlock_rdlock(&cerrojoSala);
    int resultado = LOCAL_ROOM_NOT_READY;
    if (haySala && consolaActual == EmuConsolaDS) {
        uint8_t mac[6];
        macDS(mac, NULL);
        resultado = local_room_join(nombre.UTF8String, mac, direccion.UTF8String, LOCAL_ROOM_PORT);
    } else if (haySala && consolaActual == EmuConsola3DS && salas3DS.entrar) {
        resultado = salas3DS.entrar(nombre.UTF8String, direccion.UTF8String, 24872);
    }
    pthread_rwlock_unlock(&cerrojoSala);
    EmuLog("Entrar en una sala: %d", resultado);
    return resultado;
}

- (void)salirDeSala {
    pthread_rwlock_rdlock(&cerrojoSala);
    if (haySala && consolaActual == EmuConsolaDS) local_room_leave();
    else if (haySala && consolaActual == EmuConsola3DS && salas3DS.salir) salas3DS.salir();
    pthread_rwlock_unlock(&cerrojoSala);
}

- (nullable NSArray<NSString *> *)miembrosDeSala {
    char nombres[1024] = {0};
    int cuantos = -1;
    pthread_rwlock_rdlock(&cerrojoSala);
    if (haySala && consolaActual == EmuConsolaDS) cuantos = local_room_members(nombres, sizeof(nombres));
    else if (haySala && consolaActual == EmuConsola3DS && salas3DS.miembros) cuantos = salas3DS.miembros(nombres, sizeof(nombres));
    pthread_rwlock_unlock(&cerrojoSala);
    if (cuantos < 0) return nil;
    NSString *texto = [NSString stringWithUTF8String:nombres] ?: @"";
    NSMutableArray<NSString *> *lista = [NSMutableArray array];
    for (NSString *nombre in [texto componentsSeparatedByString:@"\n"]) {
        if (nombre.length > 0) [lista addObject:nombre];
    }
    return lista;
}

/// En el hilo del juego, antes de cerrarlo. Espera a que acabe lo que se esté haciendo con la sala.
- (void)cerrarSala {
    pthread_rwlock_wrlock(&cerrojoSala);
    if (haySala && consolaActual == EmuConsolaDS) {
        EmuSalaCerrar();
        local_room_leave();
    } else if (haySala && consolaActual == EmuConsola3DS && salas3DS.salir) {
        salas3DS.salir();
    }
    if (haySala && camaraAzahar) camaraAzahar(NULL, 0, 0, 0);
    haySala = false;
    pthread_rwlock_unlock(&cerrojoSala);
}

// MARK: Cámara

- (void)ponerCamara:(NSData *)pixeles ancho:(NSInteger)ancho alto:(NSInteger)alto llenar:(BOOL)llenar {
    if (pixeles && (ancho <= 0 || alto <= 0 || pixeles.length < (NSUInteger)(ancho * alto * 4))) return;
    // Para que no se cierre el juego mientras se copia
    pthread_rwlock_rdlock(&cerrojoSala);
    if (haySala && consolaActual == EmuConsola3DS && camaraAzahar) camaraAzahar(pixeles.bytes, (int)ancho, (int)alto, llenar);
    pthread_rwlock_unlock(&cerrojoSala);
}

// MARK: Los refrescos de la pantalla

/// Avisa de cada refresco a EmuRitmo, desde un hilo suyo: el principal se para a ratos y el del juego casi siempre está ocupado.
/// Para acabar hay que cancelar el hilo.
- (NSThread *)escucharPantalla {
    NSThread *hilo = [[NSThread alloc] initWithBlock:^{
        CADisplayLink *enlace = [CADisplayLink displayLinkWithTarget:[EmuCore class] selector:@selector(refresco:)];
        // En las pantallas de 120 Hz, 60 seguidos: así todas las imágenes duran lo mismo
        enlace.preferredFrameRateRange = CAFrameRateRangeMake(60, 60, 60);
        [enlace addToRunLoop:NSRunLoop.currentRunLoop forMode:NSDefaultRunLoopMode];
        while (!NSThread.currentThread.cancelled) {
            @autoreleasepool {
                [NSRunLoop.currentRunLoop runMode:NSDefaultRunLoopMode beforeDate:[NSDate dateWithTimeIntervalSinceNow:0.5]];
            }
        }
        [enlace invalidate];
    }];
    hilo.name = @"emusoto.pantalla";
    hilo.qualityOfService = NSQualityOfServiceUserInteractive;
    [hilo start];
    return hilo;
}

+ (void)refresco:(CADisplayLink *)enlace {
    EmuRitmoRefresco((int64_t)(enlace.timestamp * 1e9));
}

// MARK: Lo que necesita «Traducir juego»

- (EmuMarco *)marcoActual {
    os_unfair_lock_lock(&cerrojoImagen);
    NSData *datos = marcoCrudo ? (__bridge NSData *)marcoCrudo : nil;
    unsigned ancho = marcoAncho, alto = marcoAlto;
    size_t paso = marcoPaso;
    os_unfair_lock_unlock(&cerrojoImagen);
    return datos ? [[EmuMarco alloc] initConPixeles:datos ancho:ancho alto:alto paso:paso] : nil;
}

- (NSData *)memoria {
    os_unfair_lock_lock(&cerrojoImagen);
    NSData *datos = copiaMemoria ? (__bridge NSData *)copiaMemoria : nil;
    os_unfair_lock_unlock(&cerrojoImagen);
    return datos;
}

- (void)setLeerMemoria:(BOOL)leer { atomic_store(&conMemoria, leer); }
- (BOOL)leerMemoria { return atomic_load(&conMemoria); }

// MARK: Rebobinar y trucos

/// Lo añade y olvida los más antiguos si ya hay muchos o gastan demasiada memoria: iOS cierra las apps que se pasan.
- (void)anadirMomento:(EmuMomento *)momento maximo:(NSUInteger)maximo tanda:(NSUInteger)tanda {
    const NSUInteger memoria = 192 * 1024 * 1024;
    [[self cerrojo] lock];
    if (tanda == _tandaRebobinar) {
        [_momentos addObject:momento];
        NSUInteger total = 0;
        for (EmuMomento *m in _momentos) total += m.datos.length;
        while (_momentos.count > 1 && (_momentos.count > maximo || total > memoria)) {
            total -= _momentos.firstObject.datos.length;
            [_momentos removeObjectAtIndex:0];
        }
    }
    [_cerrojoEstado unlock];
}

- (void)guardarMomentoPSP:(NSUInteger)maximo {
    if (atomic_load(&_comprimiendo)) return;
    size_t tam = nucleo.serialize_size();
    if (tam == 0) return;
    if (!_brutoRebobinar) _brutoRebobinar = [NSMutableData data];
    if (_brutoRebobinar.length != tam) _brutoRebobinar.length = tam;
    if (!nucleo.serialize(_brutoRebobinar.mutableBytes, tam)) return;
    if (!_colaRebobinar)
        _colaRebobinar = dispatch_queue_create("emusoto.rebobinar", dispatch_queue_attr_make_with_qos_class(DISPATCH_QUEUE_SERIAL, QOS_CLASS_UTILITY, 0));
    atomic_store(&_comprimiendo, true);
    [[self cerrojo] lock];
    NSUInteger tanda = _tandaRebobinar;
    [_cerrojoEstado unlock];
    NSData *bruto = _brutoRebobinar;
    dispatch_async(dispatch_get_main_queue(), ^{
        UIImage *foto = self.alFotografiar ? self.alFotografiar() : nil;
        dispatch_async(self->_colaRebobinar, ^{
            NSData *datos = [bruto compressedDataUsingAlgorithm:NSDataCompressionAlgorithmLZ4 error:nil];
            atomic_store(&self->_comprimiendo, false);
            if (!datos) return;
            EmuMomento *m = [[EmuMomento alloc] initConDatos:datos imagen:foto.CGImage];
            m.comprimido = YES;
            [self anadirMomento:m maximo:maximo tanda:tanda];
        });
    });
}

- (void)guardarMomentoRebobinar:(NSUInteger)maximo {
    if (consolaActual == EmuConsolaPSP) {
        [self guardarMomentoPSP:maximo];
        return;
    }
    size_t tam = nucleo.serialize_size();
    if (tam == 0) return;
    NSMutableData *datos = [NSMutableData dataWithLength:tam];
    if (!nucleo.serialize(datos.mutableBytes, tam)) return;
    os_unfair_lock_lock(&cerrojoImagen);
    CGImageRef imagen = ultimaImagen ? CGImageRetain(ultimaImagen) : NULL;
    os_unfair_lock_unlock(&cerrojoImagen);
    EmuMomento *m = [[EmuMomento alloc] initConDatos:datos imagen:imagen];
    m.logros = EmuLogrosProgreso();
    if (imagen) CGImageRelease(imagen);
    [self anadirMomento:m maximo:maximo tanda:_tandaRebobinar];
}

- (NSArray<EmuMomento *> *)momentosRebobinar {
    [[self cerrojo] lock];
    NSArray *lista = _momentos.reverseObjectEnumerator.allObjects ?: @[];
    [_cerrojoEstado unlock];
    return lista;
}

- (void)rebobinarA:(EmuMomento *)momento hecho:(void (^)(BOOL))hecho {
    if (!self.enMarcha) {
        if (hecho) hecho(NO);
        return;
    }
    [[self cerrojo] lock];
    _momentoPendiente = momento;
    _alRebobinar = [hecho copy];
    [_cerrojoEstado unlock];
}

- (void)ponerTrucos:(NSArray<NSString *> *)codigos {
    [[self cerrojo] lock];
    // Si son los mismos no se toca nada: en la PSP cambiarlos hace que el motor vuelva a leer todas sus opciones
    if (![codigos isEqualToArray:_trucos ?: @[]]) {
        _trucos = [codigos copy];
        _trucosCambiados = YES;
    }
    [_cerrojoEstado unlock];
}

- (void)cambiarOpciones:(NSDictionary<NSString *, NSString *> *)opciones {
    if (!self.enMarcha) return;
    [[self cerrojo] lock];
    NSMutableDictionary *todas = [NSMutableDictionary dictionaryWithDictionary:_opcionesPendientes ?: @{}];
    [todas addEntriesFromDictionary:opciones];
    _opcionesPendientes = todas;
    [_cerrojoEstado unlock];
}

/// En el hilo del núcleo, entre dos vueltas.
- (void)atenderExtras {
    [[self cerrojo] lock];
    // En modo Hardcore no se puede volver atrás ni hacer trucos: la app no lo ofrece, y aquí se asegura
    EmuMomento *momento = LogrosDuros() ? nil : _momentoPendiente;
    void (^hecho)(BOOL) = _alRebobinar;
    _momentoPendiente = nil;
    _alRebobinar = nil;
    // La PSP necesita el juego ya en su memoria, y el motor de 3DS no dice cuándo está
    BOOL admiteTrucos = !usaGPU(consolaActual) || _vueltasTrucos >= 300 ||
                        (_vueltasTrucos >= 60 && nucleo.get_memory_data && nucleo.get_memory_data(RETRO_MEMORY_SYSTEM_RAM));
    BOOL cambiarTrucos = _trucosCambiados && admiteTrucos;
    NSArray<NSString *> *trucos = cambiarTrucos && !LogrosDuros() ? _trucos : nil;
    if (cambiarTrucos) _trucosCambiados = NO;
    BOOL reiniciar = _reinicioPedido;
    _reinicioPedido = NO;
    NSDictionary<NSString *, NSString *> *opciones = _opcionesPendientes;
    _opcionesPendientes = nil;
    [_cerrojoEstado unlock];

    if (opciones) {
        [opciones enumerateKeysAndObjectsUsingBlock:^(NSString *clave, NSString *valor, BOOL *stop) {
            ponerOpcion(clave.UTF8String, valor.UTF8String);
            EmuLog("Opción cambiada: %s = %s", clave.UTF8String, valor.UTF8String);
        }];
        opcionesNuevas = true;
        if (interfazVulkan) EmuVulkanForgetImage();
    }
    if (reiniciar && nucleo.reset) {
        nucleo.reset();
        LogrosReiniciar();
        _rutaGuardada = nil;
        // Algunos motores vuelven a empezar sin ellos
        _vueltasTrucos = 0;
        [[self cerrojo] lock];
        if (_trucos.count) _trucosCambiados = YES;
        [_cerrojoEstado unlock];
        EmuLog("Juego reiniciado");
    }
    if (momento) {
        NSData *datos = momento.datos;
        if (momento.comprimido) datos = [datos decompressedDataUsingAlgorithm:NSDataCompressionAlgorithmLZ4 error:nil];
        BOOL bien = datos && nucleo.unserialize && nucleo.unserialize(datos.bytes, datos.length);
        _rutaGuardada = nil;
        EmuRelojMomentoCargado();
        if (bien) {
            EmuLogrosPonerProgreso(momento.logros);
            // Lo de después de ese momento ya no ha pasado
            [[self cerrojo] lock];
            _tandaRebobinar++;
            NSUInteger i = [_momentos indexOfObjectIdenticalTo:momento];
            if (i != NSNotFound && i + 1 < _momentos.count)
                [_momentos removeObjectsInRange:NSMakeRange(i + 1, _momentos.count - i - 1)];
            [_cerrojoEstado unlock];
        }
        EmuLog("Rebobinar: %s", bien ? "bien" : "mal");
        if (hecho) dispatch_async(dispatch_get_main_queue(), ^{ hecho(bien); });
    }
    if (cambiarTrucos && nucleo.cheat_reset && nucleo.cheat_set) {
        if (consolaActual == EmuConsolaPSP) {
            // El motor solo les hace caso con esta opción, y con ella puesta va algo más lento
            ponerOpcion("ppsspp_cheats", trucos.count ? "enabled" : "disabled");
            opcionesNuevas = true;
        }
        nucleo.cheat_reset();
        unsigned indice = 0;
        for (NSString *codigo in trucos) nucleo.cheat_set(indice++, true, codigo.UTF8String);
        EmuLog("Trucos puestos: %u", indice);
    }
}

// MARK: Lo que se guarda dentro del juego

// Los motores de 3DS y PSP escriben solos sus partidas. Los de DS, GBA y Game Boy las tienen en su memoria, y es la app quien
// las pasa a un archivo: Partidas/<extensión del juego>/<nombre>.srm (Momentos.memoria usa la misma ruta).

/// Después de abrir el juego y antes de su primera vuelta.
- (void)ponerMemoriaPartida {
    _rutaMemoria = nil;
    _memoriaEscrita = nil;
    if (usaGPU(consolaActual) || !nucleo.get_memory_data || !nucleo.get_memory_size) return;
    NSString *carpeta = [@(rutaPartidas) stringByAppendingPathComponent:_ruta.pathExtension.lowercaseString];
    NSString *nombre = _ruta.lastPathComponent.stringByDeletingPathExtension;
    _rutaMemoria = [carpeta stringByAppendingPathComponent:[nombre stringByAppendingString:@".srm"]];
    void *sitio = nucleo.get_memory_data(RETRO_MEMORY_SAVE_RAM);
    size_t tam = nucleo.get_memory_size(RETRO_MEMORY_SAVE_RAM);
    if (!sitio || tam == 0) return;
    if ([NSFileManager.defaultManager fileExistsAtPath:_rutaMemoria]) {
        NSData *guardada = [NSData dataWithContentsOfFile:_rutaMemoria];
        if (!guardada) {
            // Está pero no se puede leer: mejor no escribir encima
            EmuLog("Partida del juego: no se pudo leer");
            _rutaMemoria = nil;
            return;
        }
        memcpy(sitio, guardada.bytes, MIN(tam, guardada.length));
        EmuLog("Partida del juego: %lu bytes", (unsigned long)guardada.length);
    }
    _memoriaEscrita = [NSData dataWithBytes:sitio length:tam];
}

/// Algunos cartuchos de Game Boy (Pokémon Oro, Plata y Cristal) llevan un reloj con su propia pila, que sigue contando con el juego
/// cerrado. Va en un archivo aparte, al lado de la partida: <nombre>.rtc
- (NSString *)rutaRelojCartucho {
    return [_rutaMemoria.stringByDeletingPathExtension stringByAppendingPathExtension:@"rtc"];
}

- (void)ponerRelojCartucho {
    _relojEscrito = nil;
    if (!_rutaMemoria || consolaActual != EmuConsolaGBA) return;
    void *sitio = nucleo.get_memory_data(RETRO_MEMORY_RTC);
    size_t tam = nucleo.get_memory_size(RETRO_MEMORY_RTC);
    NSData *guardado = [NSData dataWithContentsOfFile:[self rutaRelojCartucho]];
    if (!sitio || tam == 0 || guardado.length != tam) return;
    memcpy(sitio, guardado.bytes, tam);
    _relojEscrito = guardado;
}

- (void)guardarRelojCartucho {
    if (!_rutaMemoria || consolaActual != EmuConsolaGBA) return;
    const char *sitio = nucleo.get_memory_data(RETRO_MEMORY_RTC);
    size_t tam = nucleo.get_memory_size(RETRO_MEMORY_RTC);
    if (!sitio || tam == 0) return;
    // Hasta que se guarda por primera vez dentro del juego está en blanco: todos los bytes iguales
    bool vacio = true;
    for (size_t i = 1; i < tam && vacio; i++) vacio = sitio[i] == sitio[0];
    if (vacio || (_relojEscrito.length == tam && memcmp(_relojEscrito.bytes, sitio, tam) == 0)) return;
    NSData *nuevo = [NSData dataWithBytes:sitio length:tam];
    [NSFileManager.defaultManager createDirectoryAtPath:_rutaMemoria.stringByDeletingLastPathComponent withIntermediateDirectories:YES attributes:nil error:nil];
    if ([nuevo writeToFile:[self rutaRelojCartucho] options:NSDataWritingAtomic error:nil]) _relojEscrito = nuevo;
}

/// La escribe solo si ha cambiado.
- (void)guardarMemoriaPartida {
    if (!_rutaMemoria) return;
    [self guardarRelojCartucho];
    const void *sitio = nucleo.get_memory_data(RETRO_MEMORY_SAVE_RAM);
    size_t tam = nucleo.get_memory_size(RETRO_MEMORY_SAVE_RAM);
    if (!sitio || tam == 0) return;
    if (_memoriaEscrita.length == tam && memcmp(_memoriaEscrita.bytes, sitio, tam) == 0) return;
    NSData *nueva = [NSData dataWithBytes:sitio length:tam];
    [NSFileManager.defaultManager createDirectoryAtPath:_rutaMemoria.stringByDeletingLastPathComponent withIntermediateDirectories:YES attributes:nil error:nil];
    NSError *error = nil;
    // De una vez: si la app se cierra a medias, lo de antes sigue bien
    if (![nueva writeToFile:_rutaMemoria options:NSDataWritingAtomic error:&error]) {
        EmuLog("Partida del juego: no se pudo guardar (%s)", error.localizedDescription.UTF8String);
        return;
    }
    _memoriaEscrita = nueva;
}

// MARK: Momentos guardados

- (NSLock *)cerrojo {
    @synchronized(self) {
        if (!_cerrojoEstado) _cerrojoEstado = [NSLock new];
        return _cerrojoEstado;
    }
}

- (void)guardarEstadoEn:(NSString *)ruta hecho:(void (^)(BOOL))hecho {
    [self pedirEstado:ruta guardar:YES hecho:hecho];
}

- (void)cargarEstadoDe:(NSString *)ruta hecho:(void (^)(BOOL))hecho {
    [self pedirEstado:ruta guardar:NO hecho:hecho];
}

- (void)guardarAlSalirEn:(NSString *)ruta {
    [[self cerrojo] lock];
    _rutaAlSalir = [ruta copy];
    [_cerrojoEstado unlock];
}

- (void)pedirEstado:(NSString *)ruta guardar:(BOOL)guardar hecho:(void (^)(BOOL))hecho {
    if (!self.enMarcha || !nucleo.serialize_size) {
        if (hecho) hecho(NO);
        return;
    }
    [[self cerrojo] lock];
    _rutaPendiente = [ruta copy];
    _pendienteEsGuardar = guardar;
    _alAcabarEstado = [hecho copy];
    [_cerrojoEstado unlock];
}

- (void)atenderEstado {
    [[self cerrojo] lock];
    NSString *ruta = _rutaPendiente;
    BOOL guardar = _pendienteEsGuardar;
    void (^hecho)(BOOL) = _alAcabarEstado;
    _rutaPendiente = nil;
    _alAcabarEstado = nil;
    [_cerrojoEstado unlock];
    if (!ruta) return;
    BOOL bien = guardar ? [self guardarYa:ruta] : [self cargarYa:ruta];
    if (hecho) dispatch_async(dispatch_get_main_queue(), ^{ hecho(bien); });
}

- (BOOL)guardarYa:(NSString *)ruta {
    if (!nucleo.serialize_size || !nucleo.serialize) return NO;
    // El juego no ha avanzado desde la última vez, por ejemplo al bajar los avisos de iOS en pausa. En 3DS se nota lo que tarda
    if (_vueltaGuardada == _vueltasJuego && [ruta isEqualToString:_rutaGuardada] && [NSFileManager.defaultManager fileExistsAtPath:ruta]) return YES;
    if (usaGPU(consolaActual) && atomic_load(&appOculta)) {
        EmuLog("Guardar momento: la app ya no se ve");
        return NO;
    }
    size_t tam = nucleo.serialize_size();
    if (tam == 0) {
        EmuLog("Guardar momento: el núcleo no puede ahora");
        return NO;
    }
    NSMutableData *datos = [NSMutableData dataWithLength:tam];
    if (!nucleo.serialize(datos.mutableBytes, tam)) {
        EmuLog("Guardar momento: falló");
        return NO;
    }
    // Primero a un archivo nuevo: si la app se cierra a medias, lo de antes sigue bien
    NSString *nuevo = [ruta stringByAppendingString:@".new"];
    [NSFileManager.defaultManager createDirectoryAtPath:ruta.stringByDeletingLastPathComponent withIntermediateDirectories:YES attributes:nil error:nil];
    // rename() cambia uno por otro de una vez: nunca hay un rato sin ninguno de los dos
    BOOL bien = [datos writeToFile:nuevo atomically:NO] && rename(nuevo.fileSystemRepresentation, ruta.fileSystemRepresentation) == 0;
    // Con el móvil lleno queda un trozo que no sirve y ocupa
    if (!bien) unlink(nuevo.fileSystemRepresentation);
    if (bien) {
        _rutaGuardada = ruta;
        _vueltaGuardada = _vueltasJuego;
    }
    if (bien && consolaActual == EmuConsolaDS) EmuLogrosGuardarCon(ruta, datos);
    EmuLog("Momento guardado (%zu bytes): %s", tam, bien ? "bien" : "mal");
    return bien;
}

- (BOOL)cargarYa:(NSString *)ruta {
    if (!nucleo.unserialize || LogrosDuros()) return NO;
    NSData *datos = [NSData dataWithContentsOfFile:ruta];
    if (!datos.length) return NO;
    BOOL bien = nucleo.unserialize(datos.bytes, datos.length);
    _rutaGuardada = nil;
    EmuRelojMomentoCargado();
    if (bien) EmuLogrosCargarCon(ruta, datos);
    EmuLog("Momento cargado: %s", bien ? "bien" : "mal");
    return bien;
}

- (void)terminarHilo {
    // Los momentos para volver atrás gastan mucha memoria y ya no sirven
    [[self cerrojo] lock];
    _momentos = [NSMutableArray array];
    _tandaRebobinar++;
    [_cerrojoEstado unlock];
    _brutoRebobinar = nil;
    atomic_store(&enPausa, false);
    EmuLogClose();
    dispatch_async(dispatch_get_main_queue(), ^{
        self.enMarcha = NO;
        void (^hecho)(void) = self->_alCerrar;
        self->_alCerrar = nil;
        if (hecho) hecho();
    });
}

// MARK: Sonido

- (void)vigilarSonido {
    _colaSonido = dispatch_queue_create("emusoto.sonido", DISPATCH_QUEUE_SERIAL);
    NSNotificationCenter *avisos = NSNotificationCenter.defaultCenter;
    // Al enchufar unos cascos o cambiar de uso, iOS para los motores de sonido
    [avisos addObserver:self selector:@selector(salidaCambiada) name:AVAudioEngineConfigurationChangeNotification object:nil];
    // Una llamada o Siri también
    [avisos addObserver:self selector:@selector(sonidoInterrumpido:) name:AVAudioSessionInterruptionNotification object:nil];
    [avisos addObserver:self selector:@selector(sonidoReiniciado) name:AVAudioSessionMediaServicesWereResetNotification object:nil];
}

- (void)salidaCambiada {
    dispatch_async(_colaSonido, ^{
        // Durante una interrupción no se pelea por el sonido: vuelve cuando acaba o al seguir jugando
        if (!self->_sonidoCortado) [self revisarSonidoYa];
    });
}

- (void)sonidoInterrumpido:(NSNotification *)aviso {
    const BOOL empieza = [aviso.userInfo[AVAudioSessionInterruptionTypeKey] unsignedIntegerValue] == AVAudioSessionInterruptionTypeBegan;
    dispatch_async(_colaSonido, ^{
        if (!self->_motorAudio) return;
        self->_sonidoCortado = YES;
        EmuLog("Sonido: %s", empieza ? "interrumpido" : "fin de la interrupción");
        // iOS no siempre avisa del final: al volver al juego, `pausar:` lo revisa también
        if (!empieza) [self revisarSonidoYa];
    });
}

- (void)sonidoReiniciado {
    dispatch_async(_colaSonido, ^{
        if (!self->_motorAudio) return;
        EmuLog("Sonido: iOS ha reiniciado el servicio");
        self->_sonidoCortado = YES;
        self->_motorCaducado = YES;
        [self revisarSonidoYa];
    });
}

/// Enciende o apaga el micrófono según haga falta, y vuelve a arrancar lo que iOS haya parado.
- (void)revisarSonido {
    dispatch_async(_colaSonido, ^{ [self revisarSonidoYa]; });
}

/// En la cola del sonido.
- (void)revisarSonidoYa {
    // Con el juego cerrado no hay nada que revisar. En pausa el micrófono se apaga: iOS enseña un punto naranja mientras escucha
    if (!_motorAudio) return;
    BOOL quiere = atomic_load(&microPedido) && !atomic_load(&pausado) &&
                  AVAudioApplication.sharedInstance.recordPermission == AVAudioApplicationRecordPermissionGranted;
    if (_motorMicro && (!quiere || _sonidoCortado || !_motorMicro.isRunning)) [self apagarMicro];
    if (quiere && !_motorMicro) [self encenderMicro];
    if (atomic_load(&pausado) || (_motorAudio.isRunning && !_sonidoCortado)) return;
    if ([self reanudarSonido]) {
        _sonidoCortado = NO;
        EmuLog("Sonido: ha vuelto");
    } else {
        [self reintentarSonido];
    }
}

/// Vuelve a pedir el sonido a iOS y arranca el motor. NO si todavía no se puede, como al volver al juego sin colgar.
- (BOOL)reanudarSonido {
    AVAudioSession *sesion = AVAudioSession.sharedInstance;
    NSError *error = nil;
    if (!_motorMicro) [sesion setCategory:AVAudioSessionCategoryPlayback error:nil];
    if (![sesion setActive:YES error:&error]) {
        EmuLog("Sonido: iOS no lo da todavía (%s)", error.localizedDescription.UTF8String);
        return NO;
    }
    if (_motorCaducado) {
        [self montarMotor];
        _motorCaducado = NO;
    }
    [_motorAudio stop];
    // Sin salida, conectar el motor cerraría la app
    if ([_motorAudio.outputNode outputFormatForBus:0].sampleRate <= 0) return NO;
    // La salida puede ir ahora a otra velocidad
    [_motorAudio connect:_motorAudio.mainMixerNode to:_motorAudio.outputNode format:nil];
    if ([_motorAudio startAndReturnError:&error]) return YES;
    EmuLog("Sonido: no volvió (%s)", error.localizedDescription.UTF8String);
    return NO;
}

/// Lo prueba otra vez dentro de un momento, hasta que vuelva, se pause o se cierre el juego.
- (void)reintentarSonido {
    if (_reintentoPuesto) return;
    _reintentoPuesto = YES;
    dispatch_after(dispatch_time(DISPATCH_TIME_NOW, 2 * NSEC_PER_SEC), _colaSonido, ^{
        self->_reintentoPuesto = NO;
        [self revisarSonidoYa];
    });
}

- (void)encenderMicro {
    AVAudioSession *sesion = AVAudioSession.sharedInstance;
    NSError *error = nil;
    // Que el juego se siga oyendo por el altavoz de siempre y no por el de las llamadas
    if (![sesion setCategory:AVAudioSessionCategoryPlayAndRecord
                        mode:AVAudioSessionModeDefault
                     options:AVAudioSessionCategoryOptionDefaultToSpeaker | AVAudioSessionCategoryOptionAllowBluetoothA2DP
                       error:&error] ||
        ![sesion setActive:YES error:&error]) {
        EmuLog("Micrófono: iOS no lo deja usar (%s)", error.localizedDescription.UTF8String);
        [sesion setCategory:AVAudioSessionCategoryPlayback error:nil];
        return;
    }
    // Mientras se graba, iOS quita la vibración de los botones si no se pide
    [sesion setAllowHapticsAndSystemSoundsDuringRecording:YES error:nil];

    AVAudioEngine *motor = [[AVAudioEngine alloc] init];
    AVAudioFormat *formato = [motor.inputNode outputFormatForBus:0];
    const double hz = formato.sampleRate;
    if (hz <= 0 || formato.channelCount == 0) {
        EmuLog("Micrófono: no hay ninguno");
        [sesion setCategory:AVAudioSessionCategoryPlayback error:nil];
        return;
    }
    EmuMicroVaciar();
    AVAudioSinkNode *oido = [[AVAudioSinkNode alloc]
        initWithReceiverBlock:^OSStatus(const AudioTimeStamp *ts, AVAudioFrameCount n, const AudioBufferList *lista) {
            (void)ts;
            // Coma flotante y un canal en cada búfer: vale el primero
            if (lista->mNumberBuffers > 0) EmuMicroMeter(lista->mBuffers[0].mData, n, hz);
            return noErr;
        }];
    [motor attachNode:oido];
    [motor connect:motor.inputNode to:oido format:formato];
    if (![motor startAndReturnError:&error]) {
        EmuLog("Micrófono: no arrancó (%s)", error.localizedDescription.UTF8String);
        [sesion setCategory:AVAudioSessionCategoryPlayback error:nil];
        return;
    }
    _motorMicro = motor;
    EmuLog("Micrófono encendido a %.0f Hz", hz);
}

- (void)apagarMicro {
    [_motorMicro stop];
    _motorMicro = nil;
    [AVAudioSession.sharedInstance setCategory:AVAudioSessionCategoryPlayback error:nil];
    EmuLog("Micrófono apagado");
}

- (void)empezarSonido:(double)frecuencia {
    dispatch_sync(_colaSonido, ^{ [self empezarSonidoYa:frecuencia]; });
}

- (void)empezarSonidoYa:(double)frecuencia {
    AVAudioSession *sesion = AVAudioSession.sharedInstance;
    [sesion setCategory:AVAudioSessionCategoryPlayback error:nil];
    [sesion setActive:YES error:nil];
    _frecuenciaSonido = frecuencia;
    // Con el retraso medio, unos tres fotogramas: lo que hace falta para que un momento difícil del juego no se oiga
    EmuSonidoPreparar(frecuencia, 0.005 + 0.2 * MAX(0.05, MIN(self.retrasoSonido, 0.5)));
    _sonidoCortado = NO;
    _motorCaducado = NO;
    [self montarMotor];
    NSError *error = nil;
    if (![_motorAudio startAndReturnError:&error]) {
        EmuLog("Sonido: no arrancó (%s)", error.localizedDescription.UTF8String);
        [self reintentarSonido];
    }
}

/// Crea el motor que pide el sonido del juego, sin arrancarlo.
- (void)montarMotor {
    const double frecuencia = _frecuenciaSonido;
    AVAudioFormat *formato = [[AVAudioFormat alloc] initStandardFormatWithSampleRate:frecuencia channels:2];
    _nodoAudio = [[AVAudioSourceNode alloc] initWithFormat:formato
                                               renderBlock:^OSStatus(BOOL *silencio, const AudioTimeStamp *ts,
                                                                     AVAudioFrameCount n, AudioBufferList *lista) {
        (void)ts;
        float *izq = lista->mBuffers[0].mData;
        float *der = lista->mNumberBuffers > 1 ? lista->mBuffers[1].mData : NULL;
        EmuSonidoSacar(izq, der, n, EmuRitmoVelocidad(), atomic_load_explicit(&volumenActual, memory_order_relaxed));
        *silencio = NO;
        return noErr;
    }];
    _motorAudio = [[AVAudioEngine alloc] init];
    [_motorAudio attachNode:_nodoAudio];
    [_motorAudio connect:_nodoAudio to:_motorAudio.mainMixerNode format:formato];
}

- (void)pararSonido {
    dispatch_sync(_colaSonido, ^{
        if (self->_motorMicro) [self apagarMicro];
        [self->_motorAudio stop];
        self->_motorAudio = nil;
        self->_nodoAudio = nil;
    });
}

// MARK: Mandos

- (void)boton:(EmuBoton)boton pulsado:(BOOL)pulsado {
    NSInteger i = boton;
    if (i < 0 || i > 15) return;
    // En Azahar este botón, además de HOME, intercambia las pantallas dentro de su marco y las deja así: la app no se entera,
    // y la táctil acaba dibujada en un sitio y tocándose en otro. Las pantallas solo las cambia la app
    // En la PSP, HOME solo abre el menú de la app
    if (usaGPU(consolaActual) && boton == EmuBotonHome) return;
    unsigned bit = 1u << i;
    NSUInteger turno = ++_turno[i];
    if (pulsado) {
        _momentoPulsado[i] = mach_absolute_time();
        atomic_fetch_or(&botones, bit);
        return;
    }
    // Un toque muy rápido se alarga hasta 90 ms para que el juego llegue a verlo
    uint64_t pasado = mach_absolute_time() - _momentoPulsado[i];
    uint64_t minimo = ticksPorSegundo * 90 / 1000;
    if (pasado >= minimo) {
        atomic_fetch_and(&botones, ~bit);
        return;
    }
    double espera = (double)(minimo - pasado) / (double)ticksPorSegundo;
    dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(espera * NSEC_PER_SEC)), dispatch_get_main_queue(), ^{
        if (self->_turno[i] == turno) atomic_fetch_and(&botones, ~bit);
    });
}

- (void)cambiarTapa {
    if (consolaActual == EmuConsolaDS) atomic_store(&tapaPedida, true);
}

- (void)palancaX:(float)x y:(float)y {
    atomic_store(&palancaX, (int16_t)(fmaxf(-1, fminf(1, x)) * 32767));
    atomic_store(&palancaY, (int16_t)(fmaxf(-1, fminf(1, y)) * 32767));
}

- (void)palancaDerechaX:(float)x y:(float)y {
    atomic_store(&derechaX, (int16_t)(fmaxf(-1, fminf(1, x)) * 32767));
    atomic_store(&derechaY, (int16_t)(fmaxf(-1, fminf(1, y)) * 32767));
}

- (void)tactilX:(float)x y:(float)y pulsado:(BOOL)pulsado {
    // Coordenadas de libretro: de -0x7fff a 0x7fff sobre el marco entero
    atomic_store(&tactilX, (int16_t)((fmaxf(0, fminf(1, x)) * 2 - 1) * 0x7fff));
    atomic_store(&tactilY, (int16_t)((fmaxf(0, fminf(1, y)) * 2 - 1) * 0x7fff));
    NSUInteger turno = ++_turnoTactil;
    if (pulsado) {
        if (!_dedoPuesto) _momentoTactil = mach_absolute_time();
        _dedoPuesto = YES;
        atomic_store(&tactilPulsado, true);
        return;
    }
    _dedoPuesto = NO;
    // Como con los botones: un toque muy rápido se alarga hasta 90 ms para que el juego llegue a verlo
    uint64_t pasado = mach_absolute_time() - _momentoTactil;
    uint64_t minimo = ticksPorSegundo * 90 / 1000;
    if (pasado >= minimo) {
        atomic_store(&tactilPulsado, false);
        return;
    }
    double espera = (double)(minimo - pasado) / (double)ticksPorSegundo;
    dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(espera * NSEC_PER_SEC)), dispatch_get_main_queue(), ^{
        if (self->_turnoTactil == turno) atomic_store(&tactilPulsado, false);
    });
}

// MARK: Pantallas

static CGRect pantallaA, origenA, pantallaB, origenB;

- (void)pantallaA:(CGRect)dstA desde:(CGRect)srcA pantallaB:(CGRect)dstB desde:(CGRect)srcB escala:(CGFloat)escala {
    CGAffineTransform t = CGAffineTransformMakeScale(escala, escala);
    pantallaA = CGRectApplyAffineTransform(dstA, t);
    origenA = srcA;
    pantallaB = CGRectApplyAffineTransform(dstB, t);
    origenB = srcB;
    EmuVulkanSetScreens(pantallaA, origenA, pantallaB, origenB);
}

- (void)aplicarPantallasPendientes {
    EmuVulkanSetScreens(pantallaA, origenA, pantallaB, origenB);
}

- (void)vistaCambiada {
    EmuVulkanNeedsResize();
}

@end
