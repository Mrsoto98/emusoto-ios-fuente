import SwiftUI

/// Ajustes de la consola DS: idioma, nombre y fecha (melonDS DS los pone en su firmware al abrir el juego).
enum AjustesDS {
    static let claveIdioma = "dsIdioma"
    static let claveNombre = "dsNombre"
    static let claveFechaPropia = "dsFechaPropia"
    static let claveFecha = "dsFecha"
    static let claveColor = "dsColor"
    static let claveMes = "dsCumpleMes"
    static let claveDia = "dsCumpleDia"

    /// Los 16 colores favoritos de la DS, en el orden de la consola
    static let colores: [UInt32] = [
        0x61829A, 0xBA4900, 0xFB0018, 0xFB8AFB, 0xFB9200, 0xF3E300, 0xAAFB00, 0x00FB00,
        0x00A238, 0x49DB8A, 0x30BAF3, 0x0059F3, 0x000092, 0x8A00D3, 0xD300EB, 0xFB0092,
    ]

    static func dias(mes: Int) -> Int { [31, 29, 31, 30, 31, 30, 31, 31, 30, 31, 30, 31][min(max(mes, 1), 12) - 1] }

    /// Idiomas que tiene la DS ("auto": el del iPhone)
    struct Idioma: Identifiable {
        let id: String
        let nombre: String
    }

    static let idiomas: [Idioma] = [
        Idioma(id: "auto", nombre: "Como el iPhone"), Idioma(id: "es", nombre: "Español"), Idioma(id: "en", nombre: "English"),
        Idioma(id: "fr", nombre: "Français"), Idioma(id: "de", nombre: "Deutsch"), Idioma(id: "it", nombre: "Italiano"),
        Idioma(id: "ja", nombre: "日本語"),
    ]

    /// Las opciones del motor y el nombre, listos para EmuCore.
    static func preparar() {
        let d = UserDefaults.standard
        var opciones: [String: String] = [:]
        var idioma = d.string(forKey: claveIdioma) ?? "auto"
        if idioma == "auto" {
            let telefono = Locale.preferredLanguages.first?.prefix(2).lowercased() ?? "en"
            idioma = ["es", "ca", "fr", "de", "it", "ja"].contains(telefono) ? (telefono == "ca" ? "es" : telefono) : "en"
        }
        opciones["melonds_firmware_language"] = idioma
        // El nombre lo da la app (EmuCore.nombreJugador)
        opciones["melonds_firmware_username"] = "guess_username"
        if let color = d.object(forKey: claveColor) as? Int, colores.indices.contains(color) {
            opciones["melonds_firmware_favorite_color"] = String(color)
        }
        if let mes = d.object(forKey: claveMes) as? Int, (1...12).contains(mes) {
            opciones["melonds_firmware_birth_month"] = String(mes)
            opciones["melonds_firmware_birth_day"] = String(min(max(d.integer(forKey: claveDia), 1), dias(mes: mes)))
        }
        if d.bool(forKey: claveFechaPropia) {
            let fecha = Date(timeIntervalSince1970: d.double(forKey: claveFecha))
            let c = Calendar.current.dateComponents([.year, .month, .day, .hour, .minute], from: fecha)
            opciones["melonds_start_time_mode"] = "absolute"
            opciones["melonds_start_time_absolute_year"] = String(min(max(c.year ?? 2000, 2000), 2099))
            opciones["melonds_start_time_absolute_month"] = String(c.month ?? 1)
            opciones["melonds_start_time_absolute_day"] = String(c.day ?? 1)
            opciones["melonds_start_time_absolute_hour"] = String(c.hour ?? 0)
            opciones["melonds_start_time_absolute_minute"] = String(c.minute ?? 0)
        } else {
            // «real» solo la mira al abrir el juego, y el reloj se atrasaba lo que durase cada pausa
            opciones["melonds_start_time_mode"] = "sync"
        }
        EmuCore.shared.opcionesExtra = opciones
        let nombre = (d.string(forKey: claveNombre) ?? "").trimmingCharacters(in: .whitespaces)
        EmuCore.shared.nombreJugador = nombre.isEmpty ? "emusoto" : String(nombre.prefix(10))
    }
}

/// La tarjeta de Ajustes con lo de la DS.
struct TarjetaAjustesDS: View {
    let colores: ColoresUI
    @AppStorage(AjustesDS.claveIdioma) private var idioma = "auto"
    @AppStorage(AjustesDS.claveNombre) private var nombre = ""
    @AppStorage(AjustesDS.claveFechaPropia) private var fechaPropia = false
    @AppStorage(AjustesDS.claveFecha) private var fecha = Date().timeIntervalSince1970
    @AppStorage(AjustesDS.claveColor) private var color = 0
    @AppStorage(AjustesDS.claveMes) private var mes = 1
    @AppStorage(AjustesDS.claveDia) private var dia = 1

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text(T("Consola DS")).font(.system(size: 17, weight: .heavy, design: .rounded))
            Text(T("El idioma, tu nombre y la fecha que ven los juegos de DS. Se aplican al abrir el juego."))
                .font(.system(size: 13, weight: .semibold, design: .rounded))
                .foregroundStyle(colores.tenue)
            HStack {
                Text(T("Idioma de la consola")).font(.system(size: 15, weight: .bold, design: .rounded))
                Spacer()
                SelectorLista(titulo: "Idioma de la consola", valor: $idioma, opciones: AjustesDS.idiomas.map { ($0.id, T($0.nombre)) }, colores: colores)
            }
            HStack {
                Text(T("Tu nombre")).font(.system(size: 15, weight: .bold, design: .rounded))
                Spacer()
                TextField("emusoto", text: $nombre)
                    .multilineTextAlignment(.trailing)
                    .submitLabel(.done)
                    .font(.system(size: 15, weight: .semibold, design: .rounded))
                    .onChange(of: nombre) { _, n in if n.count > 10 { nombre = String(n.prefix(10)) } }
            }
            Text(T("Color favorito")).font(.system(size: 15, weight: .bold, design: .rounded))
            LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 6), count: 8), spacing: 8) {
                ForEach(AjustesDS.colores.indices, id: \.self) { i in
                    Circle()
                        .fill(Color(hex: AjustesDS.colores[i]))
                        .overlay(Circle().stroke(colores.texto, lineWidth: i == color ? 3 : 0).padding(-3))
                        .frame(width: 28, height: 28)
                        .padding(3)
                        .contentShape(Circle())
                        .onTapGesture {
                            Vibracion.toque()
                            color = i
                        }
                }
            }
            HStack {
                Text(T("Cumpleaños")).font(.system(size: 15, weight: .bold, design: .rounded))
                Spacer()
                SelectorLista(titulo: "Día", valor: $dia, opciones: (1...AjustesDS.dias(mes: mes)).map { ($0, "\($0)") }, colores: colores)
                SelectorLista(titulo: "Mes", valor: $mes, opciones: (1...12).map { ($0, Calendar.current.monthSymbols[$0 - 1]) }, colores: colores)
            }
            .onChange(of: mes) { _, nuevo in dia = min(dia, AjustesDS.dias(mes: nuevo)) }
            Toggle(isOn: $fechaPropia) {
                VStack(alignment: .leading, spacing: 2) {
                    Text(T("Elegir la fecha")).font(.system(size: 15, weight: .bold, design: .rounded))
                    Text(T("Apagado: la fecha y la hora del iPhone."))
                        .font(.system(size: 12, weight: .semibold, design: .rounded))
                        .foregroundStyle(colores.tenue)
                }
            }
            if fechaPropia {
                DatePicker(T("Fecha y hora"), selection: Binding(
                    get: { Date(timeIntervalSince1970: fecha) },
                    set: { fecha = $0.timeIntervalSince1970 }),
                    in: Self.desde...Self.hasta)
                    .font(.system(size: 15, weight: .bold, design: .rounded))
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(16)
        .background(RoundedRectangle(cornerRadius: 20).fill(colores.tarjeta))
        .background(RoundedRectangle(cornerRadius: 20).fill(colores.borde).offset(y: 4))
        .padding(.bottom, 4)
    }

    // La DS solo sabe contar de 2000 a 2099
    private static let desde = Calendar.current.date(from: DateComponents(year: 2000, month: 1, day: 1)) ?? .distantPast
    private static let hasta = Calendar.current.date(from: DateComponents(year: 2099, month: 12, day: 31)) ?? .distantFuture
}
