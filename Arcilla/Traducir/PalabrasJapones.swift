import Foundation

/// Lo que los juegos en japonés dicen una y otra vez, ya en español (JapaneseWords.kt en Android). Ver FrasesHechas y PalabrasMenu.
enum PalabrasJapones {
    private static let nombre = "(.{1,14}?)"
    private static let masLarga = 16

    private static let menus: [[UInt16]: String] = ([
        ("はい", "SÍ"), ("いいえ", "NO"), ("おとこのこ", "Chico"), ("おんなのこ", "Chica"), ("男の子", "Chico"), ("女の子", "Chica"), ("さいしょから", "PARTIDA NUEVA"),
        ("さいしょからはじめる", "PARTIDA NUEVA"), ("はじめから", "PARTIDA NUEVA"), ("はじめからはじめる", "PARTIDA NUEVA"), ("最初から", "PARTIDA NUEVA"),
        ("初めから", "PARTIDA NUEVA"), ("ニューゲーム", "PARTIDA NUEVA"), ("つづきから", "CONTINUAR"), ("つづきからはじめる", "CONTINUAR"), ("続きから", "CONTINUAR"),
        ("続きから始める", "CONTINUAR"), ("コンティニュー", "CONTINUAR"), ("せっていをかえる", "OPCIONES"), ("せってい", "AJUSTES"), ("設定", "AJUSTES"), ("オプション", "OPCIONES"),
        ("セーブ", "GUARDAR"), ("きろく", "GUARDAR"), ("ロード", "CARGAR"), ("レポート", "GUARDAR"), ("おわる", "SALIR"), ("終わる", "SALIR"), ("とじる", "CERRAR"),
        ("閉じる", "CERRAR"), ("もどる", "VOLVER"), ("戻る", "VOLVER"), ("やめる", "CANCELAR"), ("キャンセル", "CANCELAR"), ("けってい", "ACEPTAR"), ("決定", "ACEPTAR"),
        ("つぎへ", "SIGUIENTE"), ("次へ", "SIGUIENTE"), ("まえへ", "ANTERIOR"), ("たたかう", "LUCHAR"), ("戦う", "LUCHAR"), ("にげる", "HUIR"), ("逃げる", "HUIR"),
        ("こうげき", "ATAQUE"), ("攻撃", "ATAQUE"), ("ぼうぎょ", "DEFENSA"), ("防御", "DEFENSA"), ("すばやさ", "VELOCIDAD"), ("とくしゅ", "ESPECIAL"),
        ("とくこう", "AT. ESP."), ("とくぼう", "DEF. ESP."), ("ちから", "FUERZA"), ("まほう", "MAGIA"), ("魔法", "MAGIA"), ("じゅもん", "HECHIZOS"), ("呪文", "HECHIZOS"),
        ("とくぎ", "HABILIDADES"), ("特技", "HABILIDADES"), ("スキル", "HABILIDADES"), ("どうぐ", "OBJETOS"), ("道具", "OBJETOS"), ("アイテム", "OBJETOS"),
        ("もちもの", "OBJETOS"), ("バッグ", "BOLSA"), ("リュック", "MOCHILA"), ("そうび", "EQUIPO"), ("装備", "EQUIPO"), ("ぶき", "ARMAS"), ("武器", "ARMAS"),
        ("ぼうぐ", "ARMADURAS"), ("防具", "ARMADURAS"), ("つよさ", "ESTADO"), ("ステータス", "ESTADO"), ("さくせん", "TÁCTICAS"), ("作戦", "TÁCTICAS"),
        ("はなす", "HABLAR"), ("話す", "HABLAR"), ("しらべる", "EXAMINAR"), ("調べる", "EXAMINAR"), ("かう", "COMPRAR"), ("買う", "COMPRAR"), ("うる", "VENDER"),
        ("売る", "VENDER"), ("つかう", "USAR"), ("使う", "USAR"), ("すてる", "TIRAR"), ("捨てる", "TIRAR"), ("もたせる", "DAR"), ("いれかえる", "CAMBIAR"),
        ("なかま", "COMPAÑEROS"), ("仲間", "COMPAÑEROS"), ("ずかん", "POKÉDEX"), ("図鑑", "ENCICLOPEDIA"), ("ポケモンずかん", "POKÉDEX"), ("おかね", "DINERO"),
        ("おこづかい", "DINERO"), ("レベル", "NIVEL"), ("タイプ", "TIPO"), ("わざ", "MOVIMIENTOS"), ("なまえ", "NOMBRE"), ("名前", "NOMBRE"), ("プレイじかん", "TIEMPO"),
        ("プレイ時間", "TIEMPO"), ("はなしのはやさ", "VEL. TEXTO"), ("はやい", "RÁPIDA"), ("ふつう", "NORMAL"), ("おそい", "LENTA"), ("かんたん", "FÁCIL"),
        ("むずかしい", "DIFÍCIL"), ("あそびかた", "CÓMO SE JUEGA"), ("遊び方", "CÓMO SE JUEGA"), ("ストーリー", "HISTORIA"), ("ストーリーモード", "MODO HISTORIA"),
        ("つうしん", "CONEXIÓN"), ("通信", "CONEXIÓN"), ("マップ", "MAPA"), ("ちず", "MAPA"), ("地図", "MAPA"), ("でんわ", "TELÉFONO"), ("ポケモン", "POKÉMON"),
        ("メニュー", "MENÚ"), ("スタート", "EMPEZAR"), ("ポーズ", "PAUSA"), ("ゲームオーバー", "FIN DE LA PARTIDA"), ("しょうり", "VICTORIA"), ("勝利", "VICTORIA"),
        ("はいぼく", "DERROTA"), ("敗北", "DERROTA"), ("しあい", "PARTIDO"), ("試合", "PARTIDO"), ("チーム", "EQUIPO"), ("けす", "BORRAR"), ("消す", "BORRAR"),
        ("ともだち", "AMIGOS"), ("サウンド", "SONIDO"), ("おんがく", "MÚSICA"), ("音楽", "MÚSICA"), ("ヘルプ", "AYUDA"),
    ] as [(String, String)]).reduce(into: [:]) { $0[IndiceTextos.letras($1.0)] = $1.1 }

    static func menu(_ texto: String) -> String? { texto.utf16.count > masLarga ? nil : menus[IndiceTextos.letras(texto)] }

    private static let frases: [(Patron, ([String]) -> String)] = [
        frase("(?:あっ?！?)?やせいの\(nombre)がとびだしてきた|(?:あっ?！?)?やせいの\(nombre)があらわれた|(?:あっ?！?)?野生の\(nombre)が(?:飛び出してきた|現れた)") { "¡Un \(en($0, 0)) salvaje!" },
        frase("(?:ゆけっ|いけっ|ゆけ|いけ|行けっ|行け)！?\(nombre)") { "¡Adelante, \(en($0, 0))!" },
        frase("こうかはばつぐんだ|効果は(?:抜群|バツグン)だ") { _ in "¡Es muy eficaz!" },
        frase("こうかはいまひとつの?ようだ|効果は(?:今ひとつ|いまひとつ)の?ようだ") { _ in "No es muy eficaz…" },
        frase("\(nombre)(?:には)?こうかがないみたいだ|\(nombre)には効果がないようだ") { "¡No afecta a \(pokemon($0, 0))!" },
        frase("きゅうしょにあたった|急所に当たった") { _ in "¡Un golpe crítico!" },
        frase("しかしうまくきまらなかった|しかしうまく決まらなかった") { _ in "¡Pero falló!" },
        frase("しかし\(nombre)のこうげきははずれた|\(nombre)の(?:こうげきははずれた|攻撃は外れた)") { "¡El ataque de \(pokemon($0, 0)) falló!" },
        frase("\(nombre)はたおれた|\(nombre)は倒れた") { "¡\(pokemon($0, 0)) se debilitó!" },
        frase("\(nombre)は(\\d+)のけいけんちをもらった|\(nombre)は(\\d+)の経験値をもらった") { "¡\(en($0, 0)) ganó \(en($0, 1)) puntos de experiencia!" },
        frase("\(nombre)はレベル(\\d+)に(?:あがった|上がった)") { "¡\(en($0, 0)) subió al nivel \(en($0, 1))!" },
        frase("うまくにげきれた|うまく逃げ切れた") { _ in "¡Escapaste sin problemas!" },
        frase("にげられない|逃げられない") { _ in "¡No puedes escapar!" },
        frase("\(nombre)はどうする") { "¿Qué hará \(en($0, 0))?" },
        frase("やった！?\(nombre)をつかまえたぞ|やった！?\(nombre)を捕まえたぞ") { "¡Ya está! ¡\(en($0, 0)) atrapado!" },
        frase("\(nombre)があらわれた|\(nombre)が現れた") { "¡Ha aparecido \(pokemon($0, 0))!" },
        frase("\(nombre)はねむっている|\(nombre)はぐうぐうねむっている|\(nombre)は(?:ぐうぐう)?眠っている") { "¡\(pokemon($0, 0)) está dormido!" },
        frase("\(nombre)はどくをあびた|\(nombre)は毒を(?:あびた|浴びた)") { "¡\(pokemon($0, 0)) se envenenó!" },
        frase("\(nombre)はこんらんした|\(nombre)は混乱した") { "¡\(pokemon($0, 0)) está confuso!" },
        frase("(?:ここまでの)?(?:かつやくを)?(?:ゲームを)?(?:ポケモン)?(?:レポート|きろく|記録|セーブ)(?:に(?:かきこみますか|書きこみますか))|(?:ゲームを|データを)?(?:セーブ|記録|きろく)し(?:ますか|てもよろしいですか|てよろしいですか|てもいいですか)") { _ in "¿Quieres guardar la partida?" },
        frase("(?:セーブ|記録|きろく)し(?:ました|た)|(?:セーブ|記録|きろく)が(?:完了しました|おわりました|終わりました)") { _ in "Partida guardada." },
        frase("(?:セーブ|記録|きろく)し(?:ています|ております|ています)(?:電源を(?:切|き)らないで(?:ください|下さい)|でんげんをきらないでください)?") { _ in "GUARDANDO… NO APAGUES LA CONSOLA." },
        frase("(?:電源を(?:切|き)らないで|でんげんをきらないで)(?:ください|下さい)?") { _ in "No apagues la consola." },
        frase("しばらくお(?:まち|待ち)(?:ください|下さい)|お(?:まち|待ち)(?:ください|下さい)") { _ in "Espera un momento." },
    ]

    private static func frase(_ japones: String, _ traduccion: @escaping ([String]) -> String) -> (Patron, ([String]) -> String) { (Patron("^(?:\(japones))$"), traduccion) }

    private static func en(_ grupos: [String], _ i: Int) -> String { grupos.indices.contains(i) ? grupos[i] : "" }

    /// «てきの ピカチュウ» en español va al revés
    private static func pokemon(_ grupos: [String], _ i: Int) -> String {
        let n = en(grupos, i)
        for (japones, espanol) in [("てきの", " enemigo"), ("あいての", " enemigo"), ("敵の", " enemigo"), ("相手の", " enemigo"), ("やせいの", " salvaje"), ("野生の", " salvaje")] where n.hasPrefix(japones) {
            return n.dropFirst(japones.count) + espanol
        }
        return n
    }

    static func frase(_ texto: String) -> String? {
        let limpio = String(Japones.letrasNormales(texto).filter { !$0.isWhitespace }.reversed().drop { "！。？…▼".contains($0) }.reversed())
        if let hecha = usa(limpio) { return hecha }
        for (japones, traduccion) in frases {
            if let grupos = japones.grupos(limpio) { return traduccion(grupos.filter { !$0.isEmpty }.map(nombreLatino)) }
        }
        return nil
    }

    /// «ピカチュウの でんこうせっか». Algunos ataques también llevan un «の» dentro
    private static func usa(_ texto: String) -> String? {
        for i in texto.indices where texto[i] == "の" && i > texto.startIndex {
            if let a = ataque(String(texto[texto.index(after: i)...])) { return "¡\(pokemon([nombreLatino(String(texto[..<i]))], 0)) usa \(a)!" }
        }
        return nil
    }

    private static func nombreLatino(_ nombre: String) -> String {
        for (japones, latino) in TextosJapones.pokemon where nombre.hasSuffix(japones) {
            let antes = nombre.dropLast(japones.count)
            if !(antes.utf16.last.map(Japones.esKatakana) ?? false) { return antes + latino }
        }
        return nombre
    }

    // MARK: Pokémon

    /// Los ataques, los tipos y los objetos, con los nombres que tienen en los juegos en español (PokemonJapaneseNames.kt)
    static func cosa(_ nombre: String) -> String? { nombre.utf16.count > 14 ? nil : cosas[IndiceTextos.letras(nombre)] ?? especie(nombre) }

    /// Solo los que puede usar un Pokémon
    private static func ataque(_ nombre: String) -> String? { nombre.utf16.count > 14 ? nil : ataques[IndiceTextos.letras(nombre)] }

    /// Los nombres de los Pokémon son los mismos en todos los idiomas de Europa
    static func especie(_ nombre: String) -> String? { TextosJapones.pokemon[Japones.letrasNormales(nombre).trimmingCharacters(in: .whitespaces)] }

    private static let cosas = tabla(lista.split(separator: "\n"))
    /// Van antes que los tipos
    private static let ataques = tabla(lista.split(separator: "\n").prefix { !$0.hasPrefix("ノーマル=") })

    private static func tabla<L: Sequence>(_ lineas: L) -> [[UInt16]: String] where L.Element == Substring {
        lineas.reduce(into: [:]) { todas, linea in
            let partes = linea.split(separator: "=", maxSplits: 1)
            if partes.count == 2 { todas[IndiceTextos.letras(String(partes[0]))] = String(partes[1]) }
        }
    }

    private static let lista = """
はたく=Destructor
からてチョップ=Golpe Kárate
おうふくビンタ=Doble Bofetón
れんぞくパンチ=Puño Cometa
メガトンパンチ=Megapuño
ネコにこばん=Día de Pago
ほのおのパンチ=Puño Fuego
れいとうパンチ=Puño Hielo
かみなりパンチ=Puño Trueno
ひっかく=Arañazo
はさむ=Agarre
ハサミギロチン=Guillotina
かまいたち=Viento Cortante
つるぎのまい=Danza Espada
いあいぎり=Corte
かぜおこし=Tornado
つばさでうつ=Ataque Ala
ふきとばし=Remolino
そらをとぶ=Vuelo
しめつける=Atadura
たたきつける=Atizar
つるのムチ=Látigo Cepa
ふみつけ=Pisotón
にどげり=Doble Patada
メガトンキック=Megapatada
とびげり=Patada Salto
まわしげり=Patada Giro
すなかけ=Ataque Arena
ずつき=Golpe Cabeza
つのでつく=Cornada
みだれづき=Ataque Furia
つのドリル=Perforador
たいあたり=Placaje
のしかかり=Golpe Cuerpo
まきつく=Constricción
とっしん=Derribo
あばれる=Saña
すてみタックル=Doble Filo
しっぽをふる=Agitacola
どくばり=Picotazo Veneno
ダブルニードル=Doble Ataque
ミサイルばり=Pin Misil
にらみつける=Malicioso
かみつく=Mordisco
なきごえ=Gruñido
ほえる=Rugido
うたう=Canto
ちょうおんぱ=Supersónico
ソニックブーム=Bomba Sónica
かなしばり=Anulación
ようかいえき=Ácido
ひのこ=Ascuas
かえんほうしゃ=Lanzallamas
しろいきり=Neblina
みずでっぽう=Pistola Agua
ハイドロポンプ=Hidrobomba
なみのり=Surf
れいとうビーム=Rayo Hielo
ふぶき=Ventisca
サイケこうせん=Psicorrayo
バブルこうせん=Rayo Burbuja
オーロラビーム=Rayo Aurora
はかいこうせん=Hiperrayo
つつく=Picotazo
ドリルくちばし=Pico Taladro
じごくぐるま=Sumisión
けたぐり=Patada Baja
カウンター=Contraataque
ちきゅうなげ=Sísmico
かいりき=Fuerza
すいとる=Absorber
メガドレイン=Megaagotar
やどりぎのタネ=Drenadoras
せいちょう=Desarrollo
はっぱカッター=Hoja Afilada
ソーラービーム=Rayo Solar
どくのこな=Polvo Veneno
しびれごな=Paralizador
ねむりごな=Somnífero
はなびらのまい=Danza Pétalo
いとをはく=Disparo Demora
りゅうのいかり=Furia Dragón
ほのおのうず=Giro Fuego
でんきショック=Impactrueno
10まんボルト=Rayo
でんじは=Onda Trueno
かみなり=Trueno
いわおとし=Lanzarrocas
じしん=Terremoto
じわれ=Fisura
あなをほる=Excavar
どくどく=Tóxico
ねんりき=Confusión
サイコキネシス=Psíquico
さいみんじゅつ=Hipnosis
ヨガのポーズ=Meditación
こうそくいどう=Agilidad
でんこうせっか=Ataque Rápido
いかり=Furia
テレポート=Teletransporte
ナイトヘッド=Tinieblas
ものまね=Mimético
いやなおと=Chirrido
かげぶんしん=Doble Equipo
じこさいせい=Recuperación
かたくなる=Fortaleza
ちいさくなる=Reducción
えんまく=Pantalla de Humo
あやしいひかり=Rayo Confuso
からにこもる=Refugio
まるくなる=Rizo Defensa
バリアー=Barrera
ひかりのかべ=Pantalla de Luz
くろいきり=Niebla
リフレクター=Reflejo
きあいだめ=Foco Energía
がまん=Venganza
ゆびをふる=Metrónomo
オウムがえし=Espejo
じばく=Autodestrucción
タマゴばくだん=Bomba Huevo
したでなめる=Lengüetazo
スモッグ=Polución
ヘドロこうげき=Residuos
ホネこんぼう=Hueso Palo
だいもんじ=Llamarada
たきのぼり=Cascada
からではさむ=Tenaza
スピードスター=Meteoros
ロケットずつき=Cabezazo
とげキャノン=Clavo Cañón
からみつく=Restricción
ドわすれ=Amnesia
スプーンまげ=Kinético
タマゴうみ=Ovocuración
とびひざげり=Patada Salto Alta
へびにらみ=Deslumbrar
ゆめくい=Comesueños
どくガス=Gas Venenoso
たまなげ=Bombardeo
きゅうけつ=Chupavidas
あくまのキッス=Beso Amoroso
ゴッドバード=Ataque Aéreo
へんしん=Transformación
あわ=Burbuja
ピヨピヨパンチ=Puño Mareo
キノコのほうし=Espora
フラッシュ=Destello
サイコウェーブ=Psicoonda
はねる=Salpicadura
とける=Armadura Ácida
クラブハンマー=Martillazo
だいばくはつ=Explosión
みだれひっかき=Golpes Furia
ホネブーメラン=Huesomerang
ねむる=Descanso
いわなだれ=Avalancha
ひっさつまえば=Hipercolmillo
かくばる=Afilar
テクスチャー=Conversión
トライアタック=Triataque
いかりのまえば=Superdiente
きりさく=Cuchillada
みがわり=Sustituto
わるあがき=Forcejeo
スケッチ=Esquema
トリプルキック=Triple Patada
どろぼう=Ladrón
クモのす=Telaraña
こころのめ=Telépata
あくむ=Pesadilla
かえんぐるま=Rueda Fuego
いびき=Ronquido
のろい=Maldición
じたばた=Azote
テクスチャー２=Conversión 2
エアロブラスト=Aerochorro
わたほうし=Esporagodón
きしかいせい=Inversión
うらみ=Rencor
こなゆき=Nieve Polvo
まもる=Protección
マッハパンチ=Ultrapuño
こわいかお=Cara Susto
だましうち=Finta
てんしのキッス=Beso Dulce
はらだいこ=Tambor
ヘドロばくだん=Bomba Lodo
どろかけ=Bofetón Lodo
オクタンほう=Pulpocañón
まきびし=Púas
でんじほう=Electrocañón
みやぶる=Profecía
みちづれ=Mismo Destino
ほろびのうた=Canto Mortal
こごえるかぜ=Viento Hielo
みきり=Detección
ボーンラッシュ=Ataque Óseo
ロックオン=Fijar Blanco
げきりん=Enfado
すなあらし=Tormenta de Arena
ギガドレイン=Gigadrenado
こらえる=Aguante
あまえる=Encanto
ころがる=Rodar
みねうち=Falso Tortazo
いばる=Fanfarronear
ミルクのみ=Batido
スパーク=Chispa
れんぞくぎり=Corte Furia
はがねのつばさ=Ala de Acero
くろいまなざし=Mal de Ojo
メロメロ=Atracción
ねごと=Sonámbulo
いやしのすず=Cascabel Cura
おんがえし=Retribución
プレゼント=Presente
やつあたり=Frustración
しんぴのまもり=Velo Sagrado
いたみわけ=Divide Dolor
せいなるほのお=Fuego Sagrado
マグニチュード=Magnitud
ばくれつパンチ=Puño Dinámico
メガホーン=Megacuerno
りゅうのいぶき=Dragoaliento
バトンタッチ=Relevo
アンコール=Otra Vez
おいうち=Persecución
こうそくスピン=Giro Rápido
あまいかおり=Dulce Aroma
アイアンテール=Cola Férrea
メタルクロー=Garra Metal
あてみなげ=Llave Vital
あさのひざし=Sol Matinal
こうごうせい=Fotosíntesis
つきのひかり=Luz Lunar
めざめるパワー=Poder Oculto
クロスチョップ=Tajo Cruzado
たつまき=Ciclón
あまごい=Danza Lluvia
にほんばれ=Día Soleado
かみくだく=Triturar
ミラーコート=Manto Espejo
じこあんじ=Autosugestión
しんそく=Velocidad Extrema
げんしのちから=Poder Pasado
シャドーボール=Bola Sombra
みらいよち=Premonición
いわくだき=Golpe Roca
うずしお=Torbellino
ふくろだたき=Paliza
ノーマル=Normal
ほのお=Fuego
みず=Agua
でんき=Eléctrico
くさ=Planta
こおり=Hielo
かくとう=Lucha
どく=Veneno
じめん=Tierra
ひこう=Volador
エスパー=Psíquico
むし=Bicho
いわ=Roca
ゴースト=Fantasma
ドラゴン=Dragón
あく=Siniestro
はがね=Acero
フェアリー=Hada
モンスターボール=Poké Ball
スーパーボール=Super Ball
ハイパーボール=Ultra Ball
マスターボール=Master Ball
サファリボール=Safari Ball
キズぐすり=Poción
いいキズぐすり=Superpoción
すごいキズぐすり=Hiperpoción
まんたんのくすり=Poción Máxima
かいふくのくすり=Restaurar Todo
げんきのかけら=Revivir
げんきのかたまり=Revivir Máximo
どくけし=Antídoto
やけどなおし=Antiquemar
こおりなおし=Antihielo
ねむけざまし=Despertar
まひなおし=Antiparalizador
なんでもなおし=Cura Total
あなぬけのヒモ=Cuerda Huida
むしよけスプレー=Repelente
シルバースプレー=Superrepelente
ゴールドスプレー=Repelente Máximo
ふしぎなアメ=Caramelo Raro
おいしいみず=Agua Fresca
サイコソーダ=Refresco
ミックスオレ=Limonada
ほのおのいし=Piedra Fuego
みずのいし=Piedra Agua
かみなりのいし=Piedra Trueno
リーフのいし=Piedra Hoja
つきのいし=Piedra Lunar
じてんしゃ=Bici
タウンマップ=Mapa
"""
}
