#import "EmuLogros.h"
#import <zlib.h>
#import "EmuLog.h"
#import "LogrosMotor.h"
#import "rc_api_runtime.h"
#import "rc_api_user.h"

static NSString *texto(const char *c) {
    return (c ? [NSString stringWithUTF8String:c] : nil) ?: @"";
}

// MARK: - Lo que ve Swift

@implementation EmuLogro

- (instancetype)initConNumero:(uint32_t)numero titulo:(const char *)titulo descripcion:(const char *)descripcion puntos:(NSInteger)puntos
                   conseguido:(BOOL)conseguido sePierde:(BOOL)sePierde dibujo:(const char *)dibujo {
    if ((self = [super init])) {
        _numero = numero;
        _titulo = texto(titulo);
        _descripcion = texto(descripcion);
        _puntos = puntos;
        _conseguido = conseguido;
        _sePierde = sePierde;
        _progreso = @"";
        _dibujo = dibujo && dibujo[0] ? [NSURL URLWithString:texto(dibujo)] : nil;
    }
    return self;
}

- (instancetype)initConLogro:(const rc_client_achievement_t *)l {
    const BOOL conseguido = l->unlocked != RC_CLIENT_ACHIEVEMENT_UNLOCKED_NONE && l->state == RC_CLIENT_ACHIEVEMENT_STATE_UNLOCKED;
    self = [self initConNumero:l->id titulo:l->title descripcion:l->description puntos:l->points conseguido:conseguido
                      sePierde:l->type == RC_CLIENT_ACHIEVEMENT_TYPE_MISSABLE dibujo:conseguido ? l->badge_url : l->badge_locked_url];
    if (self && !conseguido) {
        _progreso = texto(l->measured_progress);
        _parte = l->measured_percent / 100.0;
    }
    return self;
}

@end

@implementation EmuGrupoLogros
- (instancetype)initConTipo:(EmuTipoLogros)tipo coleccion:(NSString *)coleccion logros:(NSArray<EmuLogro *> *)logros {
    if ((self = [super init])) {
        _tipo = tipo;
        _coleccion = coleccion;
        _logros = logros;
    }
    return self;
}
@end

@implementation EmuListaLogros
- (instancetype)initConJuego:(NSString *)juego grupos:(NSArray<EmuGrupoLogros *> *)grupos {
    if ((self = [super init])) {
        _juego = juego;
        // Cada apartado, en su orden; dentro del mismo, las colecciones como vienen
        _grupos = [grupos sortedArrayWithOptions:NSSortStable usingComparator:^NSComparisonResult(EmuGrupoLogros *a, EmuGrupoLogros *b) {
            return a.tipo < b.tipo ? NSOrderedAscending : a.tipo > b.tipo ? NSOrderedDescending : NSOrderedSame;
        }];
        for (EmuGrupoLogros *g in grupos) {
            for (EmuLogro *l in g.logros) {
                _total++;
                _puntosTotales += l.puntos;
                if (!l.conseguido) continue;
                _conseguidos++;
                _puntos += l.puntos;
            }
        }
    }
    return self;
}
@end

@implementation EmuNoticiaLogros
- (instancetype)initConTipo:(EmuAvisoLogros)tipo logro:(EmuLogro *)logro titulo:(NSString *)titulo texto:(NSString *)valor
                     numero:(uint32_t)numero puesto:(NSInteger)puesto participantes:(NSInteger)participantes {
    if ((self = [super init])) {
        _tipo = tipo;
        _logro = logro;
        _titulo = titulo ?: @"";
        _texto = valor ?: @"";
        _numero = numero;
        _puesto = puesto;
        _participantes = participantes;
    }
    return self;
}
@end

// MARK: - Avisos

static void (^alAvisar)(EmuNoticiaLogros *);

static void avisar(EmuNoticiaLogros *noticia) {
    dispatch_async(dispatch_get_main_queue(), ^{
        if (alAvisar) alAvisar(noticia);
    });
}

static void avisarDe(EmuAvisoLogros tipo, EmuLogro *logro, const char *titulo, const char *valor, uint32_t numero) {
    avisar([[EmuNoticiaLogros alloc] initConTipo:tipo logro:logro titulo:texto(titulo) texto:texto(valor) numero:numero puesto:0 participantes:0]);
}

static void registrar(const char *mensaje) { EmuLog("Logros: %s", mensaje); }

/// Los datos del suceso solo valen durante la llamada: se copian aquí.
static void alSuceso(const rc_client_event_t *s) {
    EmuLogro *logro = s->achievement ? [[EmuLogro alloc] initConLogro:s->achievement] : nil;
    const rc_client_leaderboard_t *marca = s->leaderboard;
    switch (s->type) {
    case RC_CLIENT_EVENT_ACHIEVEMENT_TRIGGERED: avisarDe(EmuAvisoLogrosConseguido, logro, NULL, NULL, 0); break;
    case RC_CLIENT_EVENT_ACHIEVEMENT_CHALLENGE_INDICATOR_SHOW: avisarDe(EmuAvisoLogrosRetoEmpieza, logro, NULL, NULL, 0); break;
    case RC_CLIENT_EVENT_ACHIEVEMENT_CHALLENGE_INDICATOR_HIDE: avisarDe(EmuAvisoLogrosRetoAcaba, logro, NULL, NULL, 0); break;
    case RC_CLIENT_EVENT_ACHIEVEMENT_PROGRESS_INDICATOR_SHOW:
    case RC_CLIENT_EVENT_ACHIEVEMENT_PROGRESS_INDICATOR_UPDATE: avisarDe(EmuAvisoLogrosProgreso, logro, NULL, NULL, 0); break;
    case RC_CLIENT_EVENT_ACHIEVEMENT_PROGRESS_INDICATOR_HIDE: avisarDe(EmuAvisoLogrosProgresoFin, nil, NULL, NULL, 0); break;
    case RC_CLIENT_EVENT_LEADERBOARD_STARTED: avisarDe(EmuAvisoLogrosMarcaEmpieza, nil, marca->title, marca->description, marca->id); break;
    case RC_CLIENT_EVENT_LEADERBOARD_FAILED: avisarDe(EmuAvisoLogrosMarcaFalla, nil, marca->title, NULL, marca->id); break;
    case RC_CLIENT_EVENT_LEADERBOARD_SUBMITTED:
        avisarDe(EmuAvisoLogrosMarcaEnviada, nil, marca->title, marca->tracker_value, marca->id);
        break;
    case RC_CLIENT_EVENT_LEADERBOARD_TRACKER_SHOW:
    case RC_CLIENT_EVENT_LEADERBOARD_TRACKER_UPDATE:
        avisarDe(EmuAvisoLogrosMarcador, nil, NULL, s->leaderboard_tracker->display, s->leaderboard_tracker->id);
        break;
    case RC_CLIENT_EVENT_LEADERBOARD_TRACKER_HIDE: avisarDe(EmuAvisoLogrosMarcadorFin, nil, NULL, NULL, s->leaderboard_tracker->id); break;
    case RC_CLIENT_EVENT_LEADERBOARD_SCOREBOARD: {
        const rc_client_leaderboard_scoreboard_t *p = s->leaderboard_scoreboard;
        avisar([[EmuNoticiaLogros alloc] initConTipo:EmuAvisoLogrosPuesto logro:nil titulo:texto(marca->title) texto:texto(p->submitted_score)
                                              numero:marca->id puesto:p->new_rank participantes:p->num_entries]);
        break;
    }
    case RC_CLIENT_EVENT_GAME_COMPLETED: {
        EmuListaLogros *lista = [EmuLogros lista];
        avisar([[EmuNoticiaLogros alloc] initConTipo:EmuAvisoLogrosCompleto logro:nil titulo:lista.juego texto:nil numero:0
                                              puesto:0 participantes:0]);
        break;
    }
    case RC_CLIENT_EVENT_SERVER_ERROR:
        EmuLog("Logros: el servidor ha rechazado %s: %s", s->server_error->api ?: "?", s->server_error->error_message ?: "?");
        break;
    case RC_CLIENT_EVENT_DISCONNECTED: avisarDe(EmuAvisoLogrosSinConexion, nil, NULL, NULL, 0); break;
    case RC_CLIENT_EVENT_RECONNECTED: avisarDe(EmuAvisoLogrosConectado, nil, NULL, NULL, 0); break;
    default: break;
    }
}

static void alCargar(int resultado, const char *error) {
    if (resultado == RC_OK) {
        EmuListaLogros *lista = [EmuLogros lista];
        EmuLog("Logros: %ld de %ld conseguidos", (long)lista.conseguidos, (long)lista.total);
        avisarDe(lista.total ? EmuAvisoLogrosListos : EmuAvisoLogrosNinguno, nil, NULL, NULL, 0);
        return;
    }
    EmuLog("Logros: no se han podido cargar (%d): %s", resultado, error ?: "");
    const BOOL llaveMal = resultado == RC_INVALID_CREDENTIALS || resultado == RC_EXPIRED_TOKEN || resultado == RC_ACCESS_DENIED;
    avisarDe(resultado == RC_NO_GAME_LOADED ? EmuAvisoLogrosNinguno : llaveMal ? EmuAvisoLogrosCaducada : EmuAvisoLogrosFallo, nil, NULL, error, 0);
}

// MARK: - Internet

/// Cómo se presenta la app, como piden sus normas: nombre y versión, sistema y versión de rcheevos.
static NSString *quienSoy(void) {
    static NSString *nombre;
    static dispatch_once_t una;
    dispatch_once(&una, ^{
        char rc[64];
        rc_client_get_user_agent_clause(NULL, rc, sizeof(rc));
        NSOperatingSystemVersion v = NSProcessInfo.processInfo.operatingSystemVersion;
        nombre = [NSString stringWithFormat:@"emusoto/%@ (iOS %ld.%ld) %s", NSBundle.mainBundle.infoDictionary[@"CFBundleShortVersionString"] ?: @"0",
                                            (long)v.majorVersion, (long)v.minorVersion, rc];
    });
    return nombre;
}

/// `hecho` no va en el hilo principal. Sin respuesta, `estado` es RC_API_SERVER_RESPONSE_RETRYABLE_CLIENT_ERROR.
static void enviar(const char *url, const char *datos, const char *tipo, void (^hecho)(int estado, NSData *cuerpo)) {
    NSURL *destino = [NSURL URLWithString:texto(url)];
    if (!destino) {
        hecho(RC_API_SERVER_RESPONSE_CLIENT_ERROR, nil);
        return;
    }
    static NSURLSession *sesion;
    static dispatch_once_t una;
    dispatch_once(&una, ^{
        // Sin guardar nada en el móvil: las peticiones llevan la llave de la cuenta
        NSURLSessionConfiguration *c = NSURLSessionConfiguration.ephemeralSessionConfiguration;
        c.timeoutIntervalForRequest = 30;
        c.HTTPAdditionalHeaders = @{@"User-Agent": quienSoy()};
        sesion = [NSURLSession sessionWithConfiguration:c];
    });
    NSMutableURLRequest *peticion = [NSMutableURLRequest requestWithURL:destino];
    if (datos) {
        peticion.HTTPMethod = @"POST";
        peticion.HTTPBody = [NSData dataWithBytes:datos length:strlen(datos)];
        [peticion setValue:tipo ? texto(tipo) : @"application/x-www-form-urlencoded" forHTTPHeaderField:@"Content-Type"];
    }
    [[sesion dataTaskWithRequest:peticion completionHandler:^(NSData *cuerpo, NSURLResponse *respuesta, NSError *error) {
        if (error) {
            EmuLog("Logros: sin conexión (%ld)", (long)error.code);
            hecho(RC_API_SERVER_RESPONSE_RETRYABLE_CLIENT_ERROR, nil);
        } else {
            hecho((int)((NSHTTPURLResponse *)respuesta).statusCode, cuerpo);
        }
    }] resume];
}

static void pedir(uint32_t numero, const char *url, const char *datos, const char *tipo) {
    enviar(url, datos, tipo, ^(int estado, NSData *cuerpo) { LogrosRespuesta(numero, estado, cuerpo.bytes, cuerpo.length); });
}

static rc_api_server_response_t comoRespuesta(int estado, NSData *cuerpo) {
    return (rc_api_server_response_t){cuerpo.length ? cuerpo.bytes : "", cuerpo.length, estado};
}

/// Para pedir algo fuera de una partida. Suelta la petición.
static void enviarYSoltar(rc_api_request_t *peticion, int resultado, void (^hecho)(int estado, NSData *cuerpo)) {
    if (resultado == RC_OK) enviar(peticion->url, peticion->post_data, peticion->content_type, hecho);
    else hecho(RC_API_SERVER_RESPONSE_CLIENT_ERROR, nil);
    rc_api_destroy_request(peticion);
}

// MARK: - La lista del juego abierto

static EmuTipoLogros tipoDe(uint8_t grupo) {
    switch (grupo) {
    case RC_CLIENT_ACHIEVEMENT_BUCKET_UNSYNCED: return EmuTipoLogrosPendientes;
    case RC_CLIENT_ACHIEVEMENT_BUCKET_RECENTLY_UNLOCKED: return EmuTipoLogrosRecientes;
    case RC_CLIENT_ACHIEVEMENT_BUCKET_ACTIVE_CHALLENGE: return EmuTipoLogrosRetos;
    case RC_CLIENT_ACHIEVEMENT_BUCKET_ALMOST_THERE: return EmuTipoLogrosCasi;
    case RC_CLIENT_ACHIEVEMENT_BUCKET_UNLOCKED: return EmuTipoLogrosConseguidos;
    case RC_CLIENT_ACHIEVEMENT_BUCKET_UNSUPPORTED: return EmuTipoLogrosSinSoporte;
    default: return EmuTipoLogrosBloqueados;
    }
}

static void hacerLista(rc_client_t *cliente, void *dato) {
    rc_client_achievement_list_t *lista = rc_client_create_achievement_list(cliente, RC_CLIENT_ACHIEVEMENT_CATEGORY_CORE,
                                                                            RC_CLIENT_ACHIEVEMENT_LIST_GROUPING_PROGRESS);
    NSMutableArray<EmuGrupoLogros *> *grupos = [NSMutableArray array];
    for (uint32_t i = 0; lista && i < lista->num_buckets; i++) {
        const rc_client_achievement_bucket_t *g = &lista->buckets[i];
        NSMutableArray<EmuLogro *> *logros = [NSMutableArray array];
        for (uint32_t j = 0; j < g->num_achievements; j++) [logros addObject:[[EmuLogro alloc] initConLogro:g->achievements[j]]];
        const rc_client_subset_t *coleccion = g->subset_id ? rc_client_get_subset_info(cliente, g->subset_id) : NULL;
        [grupos addObject:[[EmuGrupoLogros alloc] initConTipo:tipoDe(g->bucket_type) coleccion:coleccion ? texto(coleccion->title) : nil logros:logros]];
    }
    if (lista) rc_client_destroy_achievement_list(lista);
    const rc_client_game_t *juego = rc_client_get_game_info(cliente);
    *(EmuListaLogros *__strong *)dato = [[EmuListaLogros alloc] initConJuego:texto(juego ? juego->title : NULL) grupos:grupos];
}

// MARK: - Swift

static NSString *usuarioPuesto, *llavePuesta;
static BOOL conDuro, conPresencia;

@implementation EmuLogros

+ (void (^)(EmuNoticiaLogros *))alAvisar { return alAvisar; }
+ (void)setAlAvisar:(void (^)(EmuNoticiaLogros *))nuevo { alAvisar = [nuevo copy]; }

+ (void)prepararConUsuario:(NSString *)usuario llave:(NSString *)llave duro:(BOOL)duro presencia:(BOOL)presencia {
    @synchronized(self) {
        usuarioPuesto = [usuario copy];
        llavePuesta = [llave copy];
        conDuro = duro;
        conPresencia = presencia;
    }
}

+ (EmuListaLogros *)lista {
    EmuListaLogros *lista = nil;
    LogrosMirar(hacerLista, &lista);
    return lista;
}

+ (void)entrarConUsuario:(NSString *)usuario contrasena:(NSString *)contrasena
                   hecho:(void (^)(NSString *, NSString *, EmuFalloLogros))hecho {
    rc_api_request_t peticion;
    const rc_api_login_request_t datos = {.username = usuario.UTF8String, .password = contrasena.UTF8String};
    enviarYSoltar(&peticion, rc_api_init_login_request(&peticion, &datos), ^(int estado, NSData *cuerpo) {
        rc_api_login_response_t r;
        const rc_api_server_response_t respuesta = comoRespuesta(estado, cuerpo);
        const int resultado = rc_api_process_login_server_response(&r, &respuesta);
        const BOOL bien = resultado == RC_OK && r.response.succeeded && r.api_token && r.api_token[0];
        NSString *nombre = bien ? texto(r.username) : nil;
        NSString *llave = bien ? texto(r.api_token) : nil;
        // Con la contraseña mal el servidor contesta y lo explica; sin eso, es que no se ha podido hablar con él
        const BOOL contesta = estado >= 400 && estado < 500 && r.response.error_message;
        const EmuFalloLogros fallo = bien ? EmuFalloLogrosNada
            : contesta || resultado == RC_INVALID_CREDENTIALS || (resultado == RC_OK && estado == 200) ? EmuFalloLogrosDatos : EmuFalloLogrosConexion;
        EmuLog("Logros: entrar en la cuenta, HTTP %d, resultado %d", estado, resultado);
        rc_api_destroy_login_response(&r);
        dispatch_async(dispatch_get_main_queue(), ^{ hecho(nombre, llave, fallo); });
    });
}

+ (void)consultarJuego:(NSString *)ruta usuario:(NSString *)usuario llave:(NSString *)llave duro:(BOOL)duro
                 hecho:(void (^)(EmuListaLogros *))hecho {
    void (^acabar)(EmuListaLogros *) = ^(EmuListaLogros *lista) { dispatch_async(dispatch_get_main_queue(), ^{ hecho(lista); }); };
    dispatch_async(dispatch_get_global_queue(QOS_CLASS_USER_INITIATED, 0), ^{
        char huella[33];
        if (!LogrosHuella(ruta.fileSystemRepresentation, huella)) {
            acabar(nil);
            return;
        }
        rc_api_request_t peticion;
        const rc_api_fetch_game_sets_request_t datos = {.username = usuario.UTF8String, .api_token = llave.UTF8String, .game_hash = huella};
        enviarYSoltar(&peticion, rc_api_init_fetch_game_sets_request(&peticion, &datos), ^(int estado, NSData *cuerpo) {
            rc_api_fetch_game_sets_response_t juego;
            const rc_api_server_response_t respuesta = comoRespuesta(estado, cuerpo);
            const int resultado = rc_api_process_fetch_game_sets_server_response(&juego, &respuesta);
            const uint32_t numero = juego.id;
            const BOOL bien = resultado == RC_OK && juego.response.succeeded && numero;
            rc_api_destroy_fetch_game_sets_response(&juego);
            if (!bien) {
                // El servidor no conoce el juego: no es un fallo, es que no tiene logros
                acabar(estado == 404 || resultado == RC_NOT_FOUND || (resultado == RC_OK && !numero && estado == 200)
                           ? [[EmuListaLogros alloc] initConJuego:@"" grupos:@[]] : nil);
                return;
            }
            rc_api_request_t otra;
            const rc_api_fetch_user_unlocks_request_t mios = {usuario.UTF8String, llave.UTF8String, numero, duro};
            enviarYSoltar(&otra, rc_api_init_fetch_user_unlocks_request(&otra, &mios), ^(int estado2, NSData *cuerpo2) {
                acabar([self listaDe:cuerpo estado:estado conseguidos:cuerpo2 estado:estado2]);
            });
        });
    });
}

+ (nullable EmuListaLogros *)listaDe:(NSData *)cuerpo estado:(int)estado conseguidos:(NSData *)cuerpo2 estado:(int)estado2 {
    NSMutableSet<NSNumber *> *conseguidos = [NSMutableSet set];
    rc_api_fetch_user_unlocks_response_t mios;
    const rc_api_server_response_t respuesta2 = comoRespuesta(estado2, cuerpo2);
    const BOOL bien2 = rc_api_process_fetch_user_unlocks_server_response(&mios, &respuesta2) == RC_OK && mios.response.succeeded;
    for (uint32_t i = 0; bien2 && i < mios.num_achievement_ids; i++) [conseguidos addObject:@(mios.achievement_ids[i])];
    rc_api_destroy_fetch_user_unlocks_response(&mios);
    if (!bien2) return nil;

    NSMutableArray<EmuGrupoLogros *> *grupos = [NSMutableArray array];
    rc_api_fetch_game_sets_response_t juego;
    const rc_api_server_response_t respuesta = comoRespuesta(estado, cuerpo);
    rc_api_process_fetch_game_sets_server_response(&juego, &respuesta);
    for (uint32_t i = 0; i < juego.num_sets; i++) {
        const rc_api_achievement_set_definition_t *c = &juego.sets[i];
        NSMutableArray<EmuLogro *> *si = [NSMutableArray array], *no = [NSMutableArray array];
        for (uint32_t j = 0; j < c->num_achievements; j++) {
            const rc_api_achievement_definition_t *l = &c->achievements[j];
            if (l->category != RC_ACHIEVEMENT_CATEGORY_CORE) continue;
            const BOOL tengo = [conseguidos containsObject:@(l->id)];
            [(tengo ? si : no) addObject:[[EmuLogro alloc] initConNumero:l->id titulo:l->title descripcion:l->description puntos:l->points
                                                              conseguido:tengo sePierde:l->type == RC_ACHIEVEMENT_TYPE_MISSABLE
                                                                  dibujo:tengo ? l->badge_url : l->badge_locked_url]];
        }
        NSString *coleccion = juego.num_sets > 1 ? texto(c->title) : nil;
        if (no.count) [grupos addObject:[[EmuGrupoLogros alloc] initConTipo:EmuTipoLogrosBloqueados coleccion:coleccion logros:no]];
        if (si.count) [grupos addObject:[[EmuGrupoLogros alloc] initConTipo:EmuTipoLogrosConseguidos coleccion:coleccion logros:si]];
    }
    EmuListaLogros *lista = [[EmuListaLogros alloc] initConJuego:texto(juego.title) grupos:grupos];
    rc_api_destroy_fetch_game_sets_response(&juego);
    return lista;
}

@end

// MARK: - Desde el hilo del núcleo

void EmuLogrosAbrir(NSString *ruta) {
    NSString *usuario, *llave;
    BOOL duro, presencia;
    @synchronized([EmuLogros class]) {
        usuario = usuarioPuesto;
        llave = llavePuesta;
        duro = conDuro;
        presencia = conPresencia;
    }
    if (!usuario.length || !llave.length) return;
    const LogrosAvisos avisos = {pedir, alSuceso, alCargar, registrar};
    const LogrosOpciones opciones = {ruta.fileSystemRepresentation, usuario.UTF8String, llave.UTF8String, duro, presencia};
    if (!LogrosAbrir(&opciones, &avisos)) {
        EmuLog("Logros: no se reconoce el juego");
        avisarDe(EmuAvisoLogrosNinguno, nil, NULL, NULL, 0);
    }
}

void EmuLogrosCerrar(void) { LogrosCerrar(); }

NSData *EmuLogrosProgreso(void) {
    size_t tam = 0;
    uint8_t *datos = LogrosGuardar(&tam);
    return datos ? [NSData dataWithBytesNoCopy:datos length:tam freeWhenDone:YES] : nil;
}

void EmuLogrosPonerProgreso(NSData *progreso) { LogrosCargar(progreso.bytes, progreso.length); }

/// El archivo empieza con la suma del momento guardado: si ese momento se cambia por otro sin tocar este archivo, no se usa.
static NSString *archivoCon(NSString *ruta) { return [ruta stringByAppendingString:@".logros"]; }

static uint32_t sumaDe(NSData *momento) { return (uint32_t)crc32(0, momento.bytes, (uInt)momento.length); }

void EmuLogrosGuardarCon(NSString *ruta, NSData *momento) {
    NSData *progreso = EmuLogrosProgreso();
    if (!progreso) {
        [NSFileManager.defaultManager removeItemAtPath:archivoCon(ruta) error:nil];
        return;
    }
    const uint32_t suma = sumaDe(momento);
    NSMutableData *datos = [NSMutableData dataWithBytes:&suma length:sizeof(suma)];
    [datos appendData:progreso];
    [datos writeToFile:archivoCon(ruta) atomically:YES];
}

void EmuLogrosCargarCon(NSString *ruta, NSData *momento) {
    if (!LogrosAbiertos()) return;
    NSData *datos = [NSData dataWithContentsOfFile:archivoCon(ruta)];
    uint32_t suma = 0;
    if (datos.length > sizeof(suma)) [datos getBytes:&suma length:sizeof(suma)];
    const BOOL vale = datos.length > sizeof(suma) && suma == sumaDe(momento);
    EmuLogrosPonerProgreso(vale ? [datos subdataWithRange:NSMakeRange(sizeof(suma), datos.length - sizeof(suma))] : nil);
}
