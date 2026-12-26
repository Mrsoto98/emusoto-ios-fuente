import Foundation

/// Lo que los Pokémon dicen una y otra vez: los combates y los mensajes del sistema. Son frases cortas, llenas de nombres y sin
/// contexto, que es justo lo que peor hace un traductor (SetPhrases.kt en Android).
enum FrasesHechas {
    private static let nombre = "(.{1,20}?)"

    private static let espanol: [(Patron, ([String]) -> String)] = [
        frase("Wild \(nombre) appeared!") { "¡Un \(en($0, 0)) salvaje!" },
        frase("The wild \(nombre) fled!|Wild \(nombre) fled!") { "¡\(en($0, 0)) ha huido!" },
        frase("\(nombre) wants to battle!") { "¡\(en($0, 0)) quiere luchar!" },
        frase("\(nombre) sent out \(nombre)!") { "¡\(en($0, 0)) saca a \(en($0, 1))!" },
        frase("Go! \(nombre)!") { "¡Adelante, \(en($0, 0))!" },
        frase("Do it! \(nombre)!") { "¡Vamos, \(en($0, 0))!" },
        frase("\(nombre) used \(nombre)!") { "¡\(pokemon($0, 0)) usa \(cosa($0, 1))!" },
        frase("It's super effective!|It's super- effective!") { _ in "¡Es muy eficaz!" },
        frase("It's not very effective…|It's not very effective\\.{3}") { _ in "No es muy eficaz…" },
        frase("It doesn't affect \(nombre)!") { "¡No afecta a \(pokemon($0, 0))!" },
        frase("A critical hit!|Critical hit!") { _ in "¡Un golpe crítico!" },
        frase("\(nombre)'s attack missed!") { "¡El ataque de \(pokemon($0, 0)) falló!" },
        frase("But it failed!") { _ in "¡Pero falló!" },
        frase("\(nombre) fainted!") { "¡\(pokemon($0, 0)) se debilitó!" },
        frase("\(nombre) gained \(nombre) EXP\\. Points!") { "¡\(en($0, 0)) ganó \(en($0, 1)) puntos de experiencia!" },
        frase("\(nombre) grew to level (\\d+)!") { "¡\(en($0, 0)) subió al nivel \(en($0, 1))!" },
        frase("\(nombre) learned \(nombre)!") { "¡\(en($0, 0)) aprendió \(cosa($0, 1))!" },
        frase("\(nombre)'s (ATTACK|DEFENSE|SPEED|SPCL\\.ATK|SPCL\\.DEF|SP\\. ATK|SP\\. DEF|SPECIAL|ACCURACY|EVASION|EVADE|evasiveness) (went up|went way up|(?:sharply |greatly )?rose|(?:sharply |greatly |harshly )?fell)!") {
            "¡\(caracteristica(en($0, 1))) de \(pokemon($0, 0)) \(cambio(en($0, 2)))!"
        },
        frase("\(nombre) is fast asleep!") { "¡\(pokemon($0, 0)) está dormido!" },
        frase("\(nombre) fell asleep!") { "¡\(pokemon($0, 0)) se durmió!" },
        frase("\(nombre) woke up!") { "¡\(pokemon($0, 0)) se despertó!" },
        frase("\(nombre) was poisoned!") { "¡\(pokemon($0, 0)) se envenenó!" },
        frase("\(nombre) was burned!") { "¡\(pokemon($0, 0)) se quemó!" },
        frase("\(nombre) was frozen solid!") { "¡\(pokemon($0, 0)) se congeló!" },
        frase("\(nombre)'s paralyzed! Maybe it can't attack!") { "¡\(pokemon($0, 0)) está paralizado! ¡Quizá no pueda atacar!" },
        frase("\(nombre)'s fully paralyzed!") { "¡\(pokemon($0, 0)) está paralizado y no se mueve!" },
        frase("\(nombre) became confused!") { "¡\(pokemon($0, 0)) está confuso!" },
        frase("It hurt itself in its confusion!") { _ in "¡Está tan confuso que se hirió a sí mismo!" },
        frase("\(nombre) flinched!") { "¡\(pokemon($0, 0)) retrocedió!" },
        frase("\(nombre) defeated \(nombre)!") { "¡\(en($0, 0)) ha vencido a \(en($0, 1))!" },
        frase("\(nombre)(?:'s| is) hurt by (?:the )?poison!") { "¡El veneno resta salud a \(pokemon($0, 0))!" },
        frase("\(nombre)(?:'s| is) hurt by (?:the|its) burn!") { "¡Las quemaduras restan salud a \(pokemon($0, 0))!" },
        frase("\(nombre)(?:'s| is) confused!") { "¡\(pokemon($0, 0)) está confuso!" },
        frase("\(nombre)'s confused no more!|\(nombre) snapped out of (?:its )?confusion!") { "¡\(pokemon($0, 0)) ya no está confuso!" },
        frase("\(nombre)(?:'s| is) frozen solid!") { "¡\(pokemon($0, 0)) está congelado!" },
        frase("\(nombre) must recharge!") { "¡\(pokemon($0, 0)) tiene que recuperarse!" },
        frase("\(nombre) was seeded!") { "¡\(pokemon($0, 0)) ha sido infectado!" },
        frase("LEECH SEED saps \(nombre)!") { "¡Las drenadoras restan salud a \(pokemon($0, 0))!" },
        frase("\(nombre) avoided the attack!|\(nombre) evaded the attack!") { "¡\(pokemon($0, 0)) esquivó el ataque!" },
        frase("\(nombre)'s \(nombre) was disabled!") { "¡\(cosa($0, 1)) de \(pokemon($0, 0)) ha sido anulado!" },
        frase("But, it failed!") { _ in "¡Pero falló!" },
        frase("It didn't affect \(nombre)!|\(nombre)(?:'s| is) unaffected!") { "¡No afecta a \(pokemon($0, 0))!" },
        frase("Nothing happened!") { _ in "¡No ha pasado nada!" },
        frase("Hit (?:the enemy )?(\\d+) times!|Hit (\\d+) time\\(s\\)!") { "¡\(en($0, 0)) golpes!" },
        frase("One-hit KO!|It's a one-hit KO!") { _ in "¡KO en un golpe!" },
        frase("\(nombre) blacked out!") { "¡\(en($0, 0)) ha perdido el conocimiento!" },
        frase("\(nombre)(?:,)? (?:enough|that's enough|OK|good)! Come back!") { "¡Basta, \(en($0, 0))! ¡Vuelve!" },
        frase("(?:The enemy's weak! )?Get'm! \(nombre)!") { "¡Ya casi está! ¡Adelante, \(en($0, 0))!" },
        frase("I know!") { _ in "¡Ya sé!" },
        frase("What will \(nombre) do\\?") { "¿Qué hará \(en($0, 0))?" },
        frase("Got away safely!") { _ in "¡Escapaste sin problemas!" },
        frase("Can't escape!") { _ in "¡No puedes escapar!" },
        frase("No! There's no running from a trainer battle!") { _ in "¡No puedes huir de un combate contra un entrenador!" },
        frase("Gotcha! \(nombre) was caught!") { "¡Ya está! ¡\(en($0, 0)) atrapado!" },
        frase("Oh no! The Pokémon broke free!") { _ in "¡Oh, no! ¡El Pokémon se ha escapado!" },
        frase("Give a nickname to \(nombre)\\?|Give a nickname to the \(nombre) you received\\?") { "¿Quieres ponerle un mote a \(en($0, 0))?" },
        frase("\(nombre) was defeated!|\(nombre) was beaten!") { "¡Has vencido a \(en($0, 0))!" },
        frase("\(nombre) got ¥(\\d+) for winning!") { "¡\(en($0, 0)) ganó ¥\(en($0, 1))!" },
        frase("\(nombre) is out of useable Pokémon!") { "¡A \(en($0, 0)) no le quedan Pokémon!" },
        frase("\(nombre) whited out!") { "¡\(en($0, 0)) ha perdido el conocimiento!" },
        frase("\(nombre) received \(nombre)\\.|\(nombre) received \(nombre)!") { "¡\(en($0, 0)) recibió \(cosa($0, 1))!" },
        frase("\(nombre) found \(nombre)!") { "¡\(en($0, 0)) encontró \(cosa($0, 1))!" },
        frase("\(nombre) put the \(nombre) in the \(nombre)\\.") { "\(en($0, 0)) guardó \(cosa($0, 1)) en \(en($0, 2))." },
        frase("Would you like to save the game\\?") { _ in "¿Quieres guardar la partida?" },
        frase("There is already a save file\\. Is it OK to overwrite\\?") { _ in "Ya hay una partida guardada. ¿Quieres reemplazarla?" },
        frase("SAVING… DON'T TURN OFF THE POWER\\.") { _ in "GUARDANDO… NO APAGUES LA CONSOLA." },
        frase("\(nombre) saved the game\\.") { "\(en($0, 0)) guardó la partida." },
    ]

    private static func frase(_ ingles: String, _ traduccion: @escaping ([String]) -> String) -> (Patron, ([String]) -> String) {
        (Patron("^(?:\(ingles))$", mayusculasIgual: true), traduccion)
    }

    private static func en(_ grupos: [String], _ i: Int) -> String { grupos.indices.contains(i) ? grupos[i] : "" }

    /// «Enemy PIDGEY» en español va al revés
    private static func pokemon(_ grupos: [String], _ i: Int) -> String {
        let n = en(grupos, i)
        let minusculas = n.lowercased()
        for (ingles, espanol) in [("enemy ", " enemigo"), ("foe ", " enemigo"), ("wild ", " salvaje")] where minusculas.hasPrefix(ingles) {
            return n.dropFirst(ingles.count) + espanol
        }
        return n
    }

    /// Un ataque o un objeto
    private static func cosa(_ grupos: [String], _ i: Int) -> String {
        let n = en(grupos, i)
        return NombresPokemon.alEspanol(n) ?? n
    }

    private static func caracteristica(_ n: String) -> String {
        switch n.uppercased() {
        case "ATTACK": "El Ataque"
        case "DEFENSE": "La Defensa"
        case "SPEED": "La Velocidad"
        case "SPCL.ATK", "SP. ATK": "El At. Esp."
        case "SPCL.DEF", "SP. DEF": "La Def. Esp."
        case "SPECIAL": "El Especial"
        case "ACCURACY": "La Precisión"
        default: "La Evasión"
        }
    }

    private static func cambio(_ n: String) -> String {
        switch n.lowercased() {
        case "went up", "rose": "subió"
        case "fell": "bajó"
        case "sharply fell", "greatly fell", "harshly fell": "bajó mucho"
        default: "subió mucho"
        }
    }

    static func alEspanol(_ texto: String) -> String? {
        if Japones.esta(en: texto) { return PalabrasJapones.frase(texto) }
        let limpio = texto.replacingOccurrences(of: "’", with: "'").trimmingCharacters(in: .whitespacesAndNewlines)
        for (ingles, traduccion) in espanol {
            // Solo una de las alternativas lleva sus nombres
            if let grupos = ingles.grupos(limpio, entero: true) { return traduccion(grupos.filter { !$0.isEmpty }) }
        }
        return nil
    }
}

/// Palabras de los menús. Sueltas dicen muy poco al traductor: «PACK» sería un paquete y «RUN», una carrera (MenuWords.kt).
enum PalabrasMenu {
    private static let espanol: [String: String] = [
        "yes": "SÍ", "no": "NO", "boy": "Chico", "girl": "Chica", "new game": "NUEVA PARTIDA", "continue": "CONTINUAR",
        "option": "OPCIONES", "options": "OPCIONES", "save": "GUARDAR", "exit": "SALIR", "cancel": "CANCELAR", "quit": "SALIR",
        "pack": "MOCHILA", "bag": "BOLSA", "item": "OBJETO", "items": "OBJETOS", "key items": "OBJETOS CLAVE", "fight": "LUCHAR",
        "run": "HUIR", "buy": "COMPRAR", "sell": "VENDER", "use": "USAR", "toss": "TIRAR", "give": "DAR", "take": "QUITAR",
        "switch": "CAMBIAR", "stats": "DATOS", "move": "MOVER", "moves": "MOVIMIENTOS", "attack": "ATAQUE", "defense": "DEFENSA",
        "speed": "VELOCIDAD", "special": "ESPECIAL", "level": "NIVEL", "type": "TIPO", "money": "DINERO", "player": "JUGADOR",
        "badges": "MEDALLAS", "play time": "TIEMPO", "time": "TIEMPO", "text speed": "VEL. TEXTO", "battle scene": "ANIMACIÓN",
        "battle style": "ESTILO", "sound": "SONIDO", "fast": "RÁPIDA", "mid": "MEDIA", "slow": "LENTA", "on": "SÍ", "off": "NO",
        "heal": "CURAR", "withdraw": "SACAR", "deposit": "DEJAR", "release": "SOLTAR", "machine": "MÁQUINA", "sel": "ELEGIR",
        "select": "ELEGIR", "start": "EMPEZAR", "back": "ATRÁS", "next": "SIGUIENTE", "mail": "CARTA", "map": "MAPA",
        "phone": "TELÉFONO", "day": "DÍA", "night": "NOCHE", "morning": "MAÑANA", "sunday": "DOMINGO", "monday": "LUNES",
        "tuesday": "MARTES", "wednesday": "MIÉRCOLES", "thursday": "JUEVES", "friday": "VIERNES", "saturday": "SÁBADO",
        // De cualquier juego
        "load": "CARGAR", "load game": "CARGAR PARTIDA", "save game": "GUARDAR PARTIDA", "settings": "AJUSTES", "equipment": "EQUIPO",
        "equip": "EQUIPAR", "magic": "MAGIA", "skill": "HABILIDAD", "skills": "HABILIDADES", "status": "ESTADO", "party": "GRUPO",
        "shop": "TIENDA", "weapon": "ARMA", "weapons": "ARMAS", "armor": "ARMADURA", "inventory": "INVENTARIO", "quest": "MISIÓN",
        "quests": "MISIONES", "pause": "PAUSA", "resume": "SEGUIR", "retry": "REINTENTAR", "restart": "REINICIAR", "return": "VOLVER",
        "game over": "FIN DE LA PARTIDA", "story": "HISTORIA", "story mode": "MODO HISTORIA", "multiplayer": "MULTIJUGADOR",
        "controls": "CONTROLES", "language": "IDIOMA", "music": "MÚSICA", "volume": "VOLUMEN", "easy": "FÁCIL", "hard": "DIFÍCIL",
        "difficulty": "DIFICULTAD", "help": "AYUDA", "credits": "CRÉDITOS", "gallery": "GALERÍA", "records": "RÉCORDS", "score": "PUNTOS",
        "high score": "RÉCORD", "stage": "FASE", "world": "MUNDO", "lives": "VIDAS", "coins": "MONEDAS", "victory": "VICTORIA",
        "defeat": "DERROTA", "confirm": "CONFIRMAR", "delete": "BORRAR", "erase": "BORRAR", "copy": "COPIAR", "team": "EQUIPO",
        "match": "PARTIDO", "friends": "AMIGOS", "training": "ENTRENAMIENTO", "goal": "GOL", "touch to start": "TOCA PARA EMPEZAR",
        "press start": "PULSA START",
    ]

    static func alEspanol(_ texto: String) -> String? {
        if Japones.esta(en: texto) { return PalabrasJapones.menu(texto) }
        let t = texto.lowercased()
        guard let a = t.firstIndex(where: \.isLetter), let b = t.lastIndex(where: \.isLetter) else { return nil }
        return espanol[String(t[a...b])]
    }
}
