// Puente con un núcleo libretro (de momento Azahar, 3DS): lo carga, le da opciones, sonido,
// botones y táctil, y lo hace correr en su propio hilo. Swift solo ve esta clase.
#import <Foundation/Foundation.h>
#import <QuartzCore/CAMetalLayer.h>
#import <CoreGraphics/CoreGraphics.h>
#import <UIKit/UIKit.h>

NS_ASSUME_NONNULL_BEGIN

/// Qué consola (y qué motor) abre el juego.
typedef NS_ENUM(NSInteger, EmuConsola) {
    /// Azahar
    EmuConsola3DS NS_SWIFT_NAME(tres) = 0,
    /// melonDS DS (siempre dibuja con el procesador)
    EmuConsolaDS NS_SWIFT_NAME(ds) = 1,
    /// mGBA: GBA, Game Boy y Game Boy Color (siempre dibuja con el procesador)
    EmuConsolaGBA NS_SWIFT_NAME(gba) = 2,
    /// PPSSPP
    EmuConsolaPSP NS_SWIFT_NAME(psp) = 3,
};

/// Un momento guardado solo para rebobinar (en memoria).
@interface EmuMomento : NSObject
/// La imagen del juego en ese momento (puede faltar)
@property (nonatomic, readonly, nullable) CGImageRef imagen;
/// Cuándo se guardó
@property (nonatomic, readonly) NSDate *fecha;
@end

/// La última imagen que ha dibujado el procesador, con los píxeles de la consola y sin filtros.
@interface EmuMarco : NSObject
/// XRGB de 32 bits
@property (nonatomic, readonly) NSData *pixeles;
@property (nonatomic, readonly) NSInteger ancho;
@property (nonatomic, readonly) NSInteger alto;
/// Bytes de cada fila
@property (nonatomic, readonly) NSInteger paso;
@end

typedef NS_ENUM(NSInteger, EmuGraficos) {
    /// GPU con Vulkan (MoltenVK): rápido
    EmuGraficosVulkan = 0,
    /// Dibujo por CPU: lento pero no depende de la GPU (modo de reserva)
    EmuGraficosSoftware = 1,
};

/// Cómo se amplía la imagen de DS, GBA y Game Boy (en 3DS y PSP no se usa).
typedef NS_ENUM(NSInteger, EmuFiltro) {
    EmuFiltroOriginal NS_SWIFT_NAME(original) = 0,
    EmuFiltroSuave NS_SWIFT_NAME(suave) = 1,
    EmuFiltroLCD NS_SWIFT_NAME(lcd) = 2,
    EmuFiltroCRT NS_SWIFT_NAME(crt) = 3,
    /// «Mejorar los dibujos» de la DS: redibuja el 2D y deja el 3D en HD como está
    EmuFiltroDibujos NS_SWIFT_NAME(dibujos) = 4,
};

/// Ids de botón de libretro (RETRO_DEVICE_ID_JOYPAD_*)
typedef NS_ENUM(NSInteger, EmuBoton) {
    EmuBotonB NS_SWIFT_NAME(b) = 0,
    EmuBotonY NS_SWIFT_NAME(y) = 1,
    EmuBotonSelect NS_SWIFT_NAME(select) = 2,
    EmuBotonStart NS_SWIFT_NAME(start) = 3,
    EmuBotonArriba NS_SWIFT_NAME(arriba) = 4,
    EmuBotonAbajo NS_SWIFT_NAME(abajo) = 5,
    EmuBotonIzquierda NS_SWIFT_NAME(izquierda) = 6,
    EmuBotonDerecha NS_SWIFT_NAME(derecha) = 7,
    EmuBotonA NS_SWIFT_NAME(a) = 8,
    EmuBotonX NS_SWIFT_NAME(x) = 9,
    EmuBotonL NS_SWIFT_NAME(l) = 10,
    EmuBotonR NS_SWIFT_NAME(r) = 11,
    EmuBotonZL NS_SWIFT_NAME(zl) = 12,
    EmuBotonZR NS_SWIFT_NAME(zr) = 13,
    EmuBotonHome NS_SWIFT_NAME(home) = 14,
    /// En la DS ese mismo botón (L3) enciende el micrófono
    EmuBotonMicro NS_SWIFT_NAME(micro) = 14,
};

@interface EmuCore : NSObject

@property (class, nonatomic, readonly, strong) EmuCore *shared;

/// Marco del modo de reserva (solo con EmuGraficosSoftware). En el hilo principal.
@property (nonatomic, copy, nullable) void (^alMarcoSoftware)(CGImageRef imagen);
/// Imágenes por segundo que se ven en pantalla. En el hilo principal, una vez por segundo.
@property (nonatomic, copy, nullable) void (^alMedir)(double imagenesPorSegundo);
/// Algo ha ido mal y la partida no puede seguir. En el hilo principal.
@property (nonatomic, copy, nullable) void (^alFallar)(NSString *mensaje);
/// El juego ya está en marcha. En el hilo principal.
@property (nonatomic, copy, nullable) void (^alEmpezar)(void);

@property (nonatomic, readonly) BOOL enMarcha;

/// Abre un juego. La capa debe estar ya en pantalla (para Vulkan). Escala: de 1 a 4.
- (void)abrirJuego:(NSString *)ruta capa:(CAMetalLayer *)capa graficos:(EmuGraficos)graficos escala:(NSInteger)escala;
/// Igual, eligiendo la consola. DS, GBA y Game Boy siempre van con EmuGraficosSoftware.
- (void)abrirJuego:(NSString *)ruta consola:(EmuConsola)consola capa:(CAMetalLayer *)capa
          graficos:(EmuGraficos)graficos escala:(NSInteger)escala;
/// Cierra el juego guardando lo que haga falta. `hecho` se llama en el hilo principal al terminar.
- (void)cerrarYDespues:(nullable void (^)(void))hecho NS_SWIFT_NAME(cerrar(despues:));
/// Pausa o reanuda (al salir de la app hay que pausar: iOS no deja usar la GPU en segundo plano).
- (void)pausar:(BOOL)pausa;
/// La app se ve o no. Mientras no se ve, la 3DS y la PSP no pueden guardar su momento, porque necesitan la GPU.
- (void)appVisible:(BOOL)visible;
/// Guarda el momento actual de la partida (lo hace el hilo del juego; `hecho` va en el hilo principal).
- (void)guardarEstadoEn:(NSString *)ruta hecho:(nullable void (^)(BOOL bien))hecho;
/// Vuelve a un momento guardado.
- (void)cargarEstadoDe:(NSString *)ruta hecho:(nullable void (^)(BOOL bien))hecho;
/// Al cerrar el juego, guarda solo el momento en esa ruta (nil: no guarda).
- (void)guardarAlSalirEn:(nullable NSString *)ruta;
/// Va más rápido (sin sonido mientras dure), a la velocidad de `velocidadRapida`.
- (void)acelerar:(BOOL)rapido;
/// Cuántas veces más rápido va al acelerar. 0: todo lo que dé el móvil.
@property (nonatomic) double velocidadRapida;
/// Reinicia el juego, como el botón de la consola.
- (void)reiniciar;

/// Volumen del juego, de 0 a 1.
@property (nonatomic) float volumen;
/// Cuánto sonido se puede acumular, en segundos (se aplica al abrir el juego).
@property (nonatomic) double retrasoSonido;
/// Cómo se amplía la imagen. Se puede cambiar mientras se juega.
@property (nonatomic) EmuFiltro filtro;

/// Opciones del motor que se ponen al abrir el juego, encima de las de siempre (clave → valor).
@property (nonatomic, copy, nullable) NSDictionary<NSString *, NSString *> *opcionesExtra;
/// Cambia opciones del motor con el juego ya abierto (solo las que el motor sabe cambiar sin reiniciar). Se ven al seguir jugando.
- (void)cambiarOpciones:(NSDictionary<NSString *, NSString *> *)opciones NS_SWIFT_NAME(cambiarOpciones(_:));
/// Nombre de la consola que se le da al juego (DS).
@property (nonatomic, copy, nullable) NSString *nombreJugador;

/// Guardar un momento cada pocos segundos para poder volver atrás (no en 3DS: su motor para el juego para guardar 300 MB).
@property (nonatomic) BOOL rebobinarActivo;
/// Cada cuántos segundos se guarda un momento y cuántos segundos se guardan en total.
@property (nonatomic) NSInteger rebobinarCada;
@property (nonatomic) NSInteger rebobinarDuracion;
/// La foto del juego en este instante. En PSP la imagen va directa a la pantalla y el motor no la tiene. En el hilo principal.
@property (nonatomic, copy, nullable) UIImage *_Nullable (^alFotografiar)(void);
/// Los momentos para volver atrás, del más reciente al más antiguo.
- (NSArray<EmuMomento *> *)momentosRebobinar;
/// Vuelve a ese momento (y olvida los de después).
- (void)rebobinarA:(EmuMomento *)momento hecho:(nullable void (^)(BOOL bien))hecho;

/// Trucos activos, cada uno con sus líneas unidas por «+». Se aplican también al abrir el juego.
- (void)ponerTrucos:(NSArray<NSString *> *)codigos;

/// La última imagen sin filtros (nil en 3DS y PSP con GPU o si aún no hay ninguna).
- (nullable EmuMarco *)marcoActual;
/// Copiar la memoria de trabajo del juego en cada imagen, para leer los textos de la pantalla.
@property (nonatomic) BOOL leerMemoria;
/// La copia de la memoria que va con la última imagen.
- (nullable NSData *)memoria;

/// «Jugar juntos» (DS y 3DS). Esperan a la red hasta 8 segundos: nunca en el hilo principal, y con un juego abierto.
/// Devuelven 0 o un número negativo con lo que ha fallado (FalloSala en Swift).
- (NSInteger)crearSala:(NSString *)nombre NS_SWIFT_NAME(crearSala(nombre:));
- (NSInteger)entrarEnSala:(NSString *)direccion nombre:(NSString *)nombre NS_SWIFT_NAME(entrarEnSala(_:nombre:));
- (void)salirDeSala;
/// Los nombres de quienes están en la sala, o nil si no se está en ninguna.
- (nullable NSArray<NSString *> *)miembrosDeSala;

/// Lo que ven las cámaras de la 3DS, en RGBA de 32 bits, hasta que se ponga otra cosa. nil: nada. Desde cualquier hilo.
/// `llenar`: ocupa toda la imagen aunque se corten los bordes. Si no, se ve entera, con blanco alrededor.
- (void)ponerCamara:(nullable NSData *)pixeles ancho:(NSInteger)ancho alto:(NSInteger)alto llenar:(BOOL)llenar
    NS_SWIFT_NAME(ponerCamara(_:ancho:alto:llenar:));

- (void)boton:(EmuBoton)boton pulsado:(BOOL)pulsado;
/// Cierra la DS o, si está cerrada, la abre.
- (void)cambiarTapa;
/// Palanca circular, de -1 a 1 (y hacia abajo positivo).
- (void)palancaX:(float)x y:(float)y;
/// C-Stick (palanca derecha), de -1 a 1.
- (void)palancaDerechaX:(float)x y:(float)y;
/// Dedo sobre el marco del núcleo, en fracciones (0…1) del marco entero.
- (void)tactilX:(float)x y:(float)y pulsado:(BOOL)pulsado;

/// Dónde va cada pantalla: dst en puntos de la vista, src en fracciones del marco. escala = contentsScale.
- (void)pantallaA:(CGRect)dstA desde:(CGRect)srcA pantallaB:(CGRect)dstB desde:(CGRect)srcB escala:(CGFloat)escala;
/// La vista ha cambiado de tamaño.
- (void)vistaCambiada;

@end

NS_ASSUME_NONNULL_END
