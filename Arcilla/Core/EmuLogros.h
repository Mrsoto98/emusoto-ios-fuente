// RetroAchievements en la DS: la cuenta, los logros del juego abierto y los avisos. LogrosMotor.c hace el trabajo; aquí está la conexión
// a internet y lo que ve Swift.
#import <Foundation/Foundation.h>

NS_ASSUME_NONNULL_BEGIN

@interface EmuLogro : NSObject
@property (nonatomic, readonly) uint32_t numero;
@property (nonatomic, readonly) NSString *titulo;
@property (nonatomic, readonly) NSString *descripcion;
@property (nonatomic, readonly) NSInteger puntos;
@property (nonatomic, readonly) BOOL conseguido;
/// Se puede perder si se avanza en el juego sin conseguirlo
@property (nonatomic, readonly) BOOL sePierde;
/// «13/47», o vacío si no se cuenta
@property (nonatomic, readonly) NSString *progreso;
/// De 0 a 1
@property (nonatomic, readonly) double parte;
/// El dibujo: en color si está conseguido
@property (nonatomic, readonly, nullable) NSURL *dibujo;
@end

/// Los apartados de la lista, en el orden en el que se enseñan.
typedef NS_ENUM(NSInteger, EmuTipoLogros) {
    EmuTipoLogrosPendientes NS_SWIFT_NAME(pendientes) = 0,
    EmuTipoLogrosRecientes NS_SWIFT_NAME(recientes),
    EmuTipoLogrosRetos NS_SWIFT_NAME(retos),
    EmuTipoLogrosCasi NS_SWIFT_NAME(casi),
    EmuTipoLogrosBloqueados NS_SWIFT_NAME(bloqueados),
    EmuTipoLogrosConseguidos NS_SWIFT_NAME(conseguidos),
    EmuTipoLogrosSinSoporte NS_SWIFT_NAME(sinSoporte),
};

@interface EmuGrupoLogros : NSObject
@property (nonatomic, readonly) EmuTipoLogros tipo;
/// Solo si el juego tiene varias colecciones de logros
@property (nonatomic, readonly, nullable) NSString *coleccion;
@property (nonatomic, readonly) NSArray<EmuLogro *> *logros;
@end

@interface EmuListaLogros : NSObject
@property (nonatomic, readonly) NSString *juego;
@property (nonatomic, readonly) NSArray<EmuGrupoLogros *> *grupos;
@property (nonatomic, readonly) NSInteger total;
@property (nonatomic, readonly) NSInteger conseguidos;
@property (nonatomic, readonly) NSInteger puntosTotales;
@property (nonatomic, readonly) NSInteger puntos;
@end

typedef NS_ENUM(NSInteger, EmuAvisoLogros) {
    /// Los logros están listos (`lista` dice cuántos hay)
    EmuAvisoLogrosListos NS_SWIFT_NAME(listos),
    /// RetroAchievements no conoce este juego o no tiene logros
    EmuAvisoLogrosNinguno NS_SWIFT_NAME(ninguno),
    /// No se han podido cargar
    EmuAvisoLogrosFallo NS_SWIFT_NAME(fallo),
    /// Hay que volver a entrar en la cuenta
    EmuAvisoLogrosCaducada NS_SWIFT_NAME(caducada),
    EmuAvisoLogrosConseguido NS_SWIFT_NAME(conseguido),
    /// Todos los del juego
    EmuAvisoLogrosCompleto NS_SWIFT_NAME(completo),
    EmuAvisoLogrosRetoEmpieza NS_SWIFT_NAME(retoEmpieza),
    EmuAvisoLogrosRetoAcaba NS_SWIFT_NAME(retoAcaba),
    EmuAvisoLogrosProgreso NS_SWIFT_NAME(progreso),
    EmuAvisoLogrosProgresoFin NS_SWIFT_NAME(progresoFin),
    /// Clasificaciones: empieza un intento, cómo va, falla, se manda y en qué puesto queda
    EmuAvisoLogrosMarcaEmpieza NS_SWIFT_NAME(marcaEmpieza),
    EmuAvisoLogrosMarcador NS_SWIFT_NAME(marcador),
    EmuAvisoLogrosMarcadorFin NS_SWIFT_NAME(marcadorFin),
    EmuAvisoLogrosMarcaFalla NS_SWIFT_NAME(marcaFalla),
    EmuAvisoLogrosMarcaEnviada NS_SWIFT_NAME(marcaEnviada),
    EmuAvisoLogrosPuesto NS_SWIFT_NAME(puesto),
    /// Hay logros sin mandar porque no hay conexión, y ya se han mandado
    EmuAvisoLogrosSinConexion NS_SWIFT_NAME(sinConexion),
    EmuAvisoLogrosConectado NS_SWIFT_NAME(conectado),
};

@interface EmuNoticiaLogros : NSObject
@property (nonatomic, readonly) EmuAvisoLogros tipo;
@property (nonatomic, readonly, nullable) EmuLogro *logro;
/// El nombre de la clasificación o del juego
@property (nonatomic, readonly) NSString *titulo;
/// El valor del marcador, o el mensaje del fallo
@property (nonatomic, readonly) NSString *texto;
/// La clasificación o el marcador
@property (nonatomic, readonly) uint32_t numero;
@property (nonatomic, readonly) NSInteger puesto;
@property (nonatomic, readonly) NSInteger participantes;
@end

typedef NS_ENUM(NSInteger, EmuFalloLogros) {
    EmuFalloLogrosNada NS_SWIFT_NAME(nada) = 0,
    /// Usuario o contraseña mal
    EmuFalloLogrosDatos NS_SWIFT_NAME(datos),
    EmuFalloLogrosConexion NS_SWIFT_NAME(conexion),
};

@interface EmuLogros : NSObject

/// Entra en la cuenta. La contraseña solo va al servidor de RetroAchievements; lo que hay que guardar es la llave que devuelve.
/// `hecho` va en el hilo principal.
+ (void)entrarConUsuario:(NSString *)usuario contrasena:(NSString *)contrasena
                   hecho:(void (^)(NSString *_Nullable usuario, NSString *_Nullable llave, EmuFalloLogros fallo))hecho
    NS_SWIFT_NAME(entrar(usuario:contrasena:hecho:));

/// Los logros de un juego que no está abierto, sin contar que se está jugando. `hecho` va en el hilo principal; nil: no se ha podido.
+ (void)consultarJuego:(NSString *)ruta usuario:(NSString *)usuario llave:(NSString *)llave duro:(BOOL)duro
                 hecho:(void (^)(EmuListaLogros *_Nullable lista))hecho NS_SWIFT_NAME(consultar(juego:usuario:llave:duro:hecho:));

/// Para el siguiente juego de DS que se abra. Sin usuario no hay logros.
+ (void)prepararConUsuario:(nullable NSString *)usuario llave:(nullable NSString *)llave duro:(BOOL)duro presencia:(BOOL)presencia
    NS_SWIFT_NAME(preparar(usuario:llave:duro:presencia:));

/// En el hilo principal.
@property (class, nonatomic, copy, nullable) void (^alAvisar)(EmuNoticiaLogros *noticia);

/// Los del juego abierto, o nil si no tiene o aún no se han cargado.
+ (nullable EmuListaLogros *)lista;

@end

NS_ASSUME_NONNULL_END

// Lo que usa EmuCore.m, siempre en el hilo del núcleo
#ifdef __cplusplus
extern "C" {
#endif

/// Con el juego de DS ya abierto.
void EmuLogrosAbrir(NSString *_Nonnull ruta);
void EmuLogrosCerrar(void);
/// Por dónde van los logros a medias en este momento, para guardarlo con él.
NSData *_Nullable EmuLogrosProgreso(void);
void EmuLogrosPonerProgreso(NSData *_Nullable progreso);
/// Lo mismo, en un archivo al lado del momento guardado.
void EmuLogrosGuardarCon(NSString *_Nonnull ruta, NSData *_Nonnull momento);
void EmuLogrosCargarCon(NSString *_Nonnull ruta, NSData *_Nonnull momento);

#ifdef __cplusplus
}
#endif
