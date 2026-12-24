import SwiftUI

/// La Nintendo DSi. El motor necesita los archivos de una consola de verdad: no hay unos libres como los de la DS.
enum DSi {
    /// Sin puntos: @AppStorage no se entera de los cambios en las claves que los llevan
    static let claveSiempre = "dsiSiempre"

    /// Con los nombres que busca el motor en su carpeta
    enum Archivo: String, CaseIterable, Identifiable {
        case bios7 = "bios7.bin", bios9 = "bios9.bin"
        case biosDSi7 = "dsi_bios7.bin", biosDSi9 = "dsi_bios9.bin"
        case firmware = "dsi_firmware.bin", nand = "dsi_nand.bin"

        var id: String { rawValue }

        var nombre: String {
            switch self {
            case .bios7: T("BIOS ARM7 de la DS")
            case .bios9: T("BIOS ARM9 de la DS")
            case .biosDSi7: T("BIOS ARM7 de la DSi")
            case .biosDSi9: T("BIOS ARM9 de la DSi")
            case .firmware: T("Firmware de la DSi")
            case .nand: T("NAND de la DSi (la memoria de la consola)")
            }
        }

        /// Lo que ocupa, para buscarlo
        var tamano: String {
            switch self {
            case .bios7: "16 KB"
            case .bios9: "4 KB"
            case .biosDSi7, .biosDSi9: "64 KB"
            case .firmware: "128 KB"
            case .nand: "240 MB"
            }
        }

        var url: URL { DSi.carpeta.appendingPathComponent(rawValue) }
        var esta: Bool { FileManager.default.fileExists(atPath: url.path) }
    }

    /// Lo que ha pasado con un archivo elegido
    enum Resultado {
        case puesto(Archivo), biosSinNombre, firmwareDeDS, nandSinClave, desconocido, sinCopiar

        var texto: String {
            switch self {
            case .puesto(let a): String(format: T("Añadido: %@"), a.nombre)
            case .biosSinNombre: T("Es una BIOS de la DSi, pero no se sabe cuál de las dos. Ponle un 7 o un 9 en el nombre.")
            case .firmwareDeDS: T("Ese firmware es de una DS. Hace falta el de la DSi.")
            case .nandSinClave: T("A esa NAND le faltan al final las claves de la consola («nocash footer»). Hay que sacarla con ellas.")
            case .desconocido: T("No es ninguno de los archivos de la DSi.")
            case .sinCopiar: T("No se ha podido copiar. Mira si queda sitio en el iPhone.")
            }
        }
    }

    /// La carpeta del sistema de los motores (rutaSistema en EmuCore)
    static var carpeta: URL {
        FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0].appendingPathComponent("emusoto/sistema", isDirectory: true)
    }

    static var completa: Bool { Archivo.allCases.allSatisfy(\.esta) }

    // MARK: Qué juegos la usan

    private static func claveJuego(_ juego: Juego) -> String {
        "dsiJuego_" + juego.url.lastPathComponent.replacingOccurrences(of: ".", with: "_")
    }

    /// Solo existe para DSi: un cartucho exclusivo o un juego de DSiWare. Es la misma cuenta que hace el motor (RequiresDSi).
    static func necesita(_ juego: Juego) -> Bool {
        guard juego.consola == .ds, let archivo = try? FileHandle(forReadingFrom: juego.url) else { return false }
        defer { try? archivo.close() }
        guard let cabecera = try? archivo.read(upToCount: 0x238) else { return false }
        let b = [UInt8](cabecera)
        guard b.count == 0x238 else { return false }
        let unidad: UInt8 = b[0x12]
        if unidad == 3 { return true }
        // DSiWare vendido por Nintendo: lleva el código de la tienda y va cifrado. El casero no, y se abre como un cartucho
        let tienda: Bool = unidad & 2 != 0 && Array(b[0x234..<0x238]) == [0x04, 0x00, 0x03, 0x00]
        let cifrado: Bool = b[0x1C] & 2 != 0
        let codigoBueno: Bool = b[0x0C..<0x10].allSatisfy { (0x30...0x39).contains($0) || (0x41...0x5A).contains($0) }
        let inicioARM9: UInt32 = UInt32(b[0x20]) | UInt32(b[0x21]) << 8 | UInt32(b[0x22]) << 16 | UInt32(b[0x23]) << 24
        return tienda && cifrado && codigoBueno && inicioARM9 >= 0x4000
    }

    /// Lo elegido para este juego o, si no se ha elegido nada, lo de Ajustes.
    static func elegida(_ juego: Juego) -> Bool {
        UserDefaults.standard.object(forKey: claveJuego(juego)) as? Bool ?? UserDefaults.standard.bool(forKey: claveSiempre)
    }

    static func elegir(_ si: Bool, _ juego: Juego) { UserDefaults.standard.set(si, forKey: claveJuego(juego)) }

    /// Se va a abrir con la DSi.
    static func usa(_ juego: Juego) -> Bool {
        guard juego.consola == .ds else { return false }
        return necesita(juego) || (elegida(juego) && completa)
    }

    static let opciones: [String: String] = [
        "melonds_console_mode": "dsi",
        "melonds_firmware_dsi_path": Archivo.firmware.rawValue,
        "melonds_dsi_nand_path": Archivo.nand.rawValue,
    ]

    // MARK: Poner y quitar los archivos

    /// Reconoce el archivo por lo que mide y lo que lleva dentro, y lo copia con el nombre que busca el motor.
    /// La NAND tarda: nunca en el hilo principal.
    static func importar(_ origen: URL) -> Resultado {
        let acceso = origen.startAccessingSecurityScopedResource()
        defer { if acceso { origen.stopAccessingSecurityScopedResource() } }
        var fallo: NSError?
        var resultado = Resultado.sinCopiar
        // Así iOS lo descarga antes si está en iCloud
        NSFileCoordinator().coordinate(readingItemAt: origen, options: [], error: &fallo) { url in
            switch reconocer(url, nombre: origen.lastPathComponent) {
            case .puesto(let a): if copiar(url, a) { resultado = .puesto(a) }
            case let otro: resultado = otro
            }
        }
        return resultado
    }

    private static func reconocer(_ url: URL, nombre: String) -> Resultado {
        guard let archivo = try? FileHandle(forReadingFrom: url), let tamano = try? archivo.seekToEnd() else { return .sinCopiar }
        defer { try? archivo.close() }
        func leer(_ sitio: UInt64, _ n: Int) -> [UInt8] {
            guard (try? archivo.seek(toOffset: sitio)) != nil, let datos = try? archivo.read(upToCount: n) else { return [] }
            return [UInt8](datos)
        }
        switch tamano {
        case 0x4000: return .puesto(.bios7)
        case 0x1000: return .puesto(.bios9)
        case 0x10000:
            let siete = nombre.contains("7"), nueve = nombre.contains("9")
            if siete == nueve { return .biosSinNombre }
            return .puesto(siete ? .biosDSi7 : .biosDSi9)
        case 0x20000, 0x40000, 0x80000:
            // El tipo de consola: 0x57 es la DSi
            return tamano == 0x20000 && leer(0x1D, 1) == [0x57] ? .puesto(.firmware) : .firmwareDeDS
        case 0xF000000, 0xF000040, 0xF580000, 0xF580040:
            let marca = Array("DSi eMMC CID/CPU".utf8)
            return leer(tamano - 0x40, 16) == marca || leer(0xFF800, 16) == marca ? .puesto(.nand) : .nandSinClave
        default: return .desconocido
        }
    }

    private static func copiar(_ url: URL, _ a: Archivo) -> Bool {
        let fm = FileManager.default
        // Primero al lado, para no perder el de antes si no cabe
        let nuevo = carpeta.appendingPathComponent(a.rawValue + ".nuevo")
        do {
            try fm.createDirectory(at: carpeta, withIntermediateDirectories: true)
            try? fm.removeItem(at: nuevo)
            try fm.copyItem(at: url, to: nuevo)
            // El motor escribe en la NAND, y el original puede ser de solo lectura
            try fm.setAttributes([.posixPermissions: 0o644], ofItemAtPath: nuevo.path)
            if a.esta { try fm.removeItem(at: a.url) }
            try fm.moveItem(at: nuevo, to: a.url)
        } catch {
            try? fm.removeItem(at: nuevo)
            return false
        }
        // La persona ya tiene el original: no hace falta llenar con él la copia de iCloud
        var valores = URLResourceValues()
        valores.isExcludedFromBackup = true
        var destino = a.url
        try? destino.setResourceValues(valores)
        return true
    }

    static func quitar() {
        for a in Archivo.allCases { try? FileManager.default.removeItem(at: a.url) }
    }
}

/// La tarjeta de Ajustes con lo de la DSi.
struct TarjetaDSi: View {
    let colores: ColoresUI
    @AppStorage(DSi.claveSiempre) private var siempre = false
    @State private var puestos: Set<DSi.Archivo> = []
    @State private var eligiendo = false
    @State private var copiando = false
    @State private var quitando = false
    @State private var mensajes: [String] = []

    var body: some View {
        TarjetaAjuste("Nintendo DSi",
                      "Para los juegos que solo van en DSi y los de DSiWare. Hacen falta seis archivos sacados de tu propia DSi: emusoto no los trae ni los puede dar.",
                      colores: colores) {
            ForEach(DSi.Archivo.allCases) { a in fila(a) }
            if copiando {
                HStack(spacing: 10) {
                    ProgressView()
                    Text(T("Copiando…"))
                }
            } else {
                BotonAjuste("Añadir archivos de la DSi", "square.and.arrow.down") { eligiendo = true }
            }
            ForEach(mensajes, id: \.self) { m in nota(m) }
            if puestos.count == DSi.Archivo.allCases.count {
                Toggle(isOn: $siempre) {
                    VStack(alignment: .leading, spacing: 2) {
                        Text(T("Abrir todos los juegos de DS en la DSi"))
                        nota(T("Apagado: solo los que la necesitan. También se elige en cada juego, al mantenerlo pulsado."))
                    }
                }
            }
            nota(T("En la DSi no se pueden guardar momentos, rebobinar ni jugar juntos: guarda dentro del juego. Las cámaras no funcionan. La primera vez que abras un juego de DSiWare hace falta internet."))
            if !puestos.isEmpty, !copiando {
                Button(T("Quitar los archivos de la DSi"), role: .destructive) { quitando = true }
            }
        }
        .tint(Tinta.amber)
        .onAppear(perform: mirar)
        .fileImporter(isPresented: $eligiendo, allowedContentTypes: [.data], allowsMultipleSelection: true) { resultado in
            guard case .success(let urls) = resultado, !urls.isEmpty else { return }
            importar(urls)
        }
        .confirmationDialog(T("¿Quitar los archivos de la DSi?"), isPresented: $quitando, titleVisibility: .visible) {
            Button(T("Quitar"), role: .destructive) {
                DSi.quitar()
                mensajes = []
                mirar()
            }
        } message: {
            Text(T("Se borran del iPhone, con lo que los juegos hayan guardado en la NAND. Tus originales no se tocan."))
        }
    }

    private func fila(_ a: DSi.Archivo) -> some View {
        let esta = puestos.contains(a)
        return HStack(spacing: 10) {
            Image(systemName: esta ? "checkmark.circle.fill" : "circle.dashed")
                .foregroundStyle(esta ? Color(hex: 0x3FAE6A) : colores.tenue)
            Text(a.nombre)
            Spacer(minLength: 0)
            Text(a.tamano).foregroundStyle(colores.tenue)
        }
        .font(.system(size: 14, weight: .bold, design: .rounded))
        .accessibilityElement(children: .combine)
        .accessibilityValue(T(esta ? "Añadido" : "Falta"))
    }

    private func nota(_ texto: String) -> some View {
        Text(texto)
            .font(.system(size: 13, weight: .semibold, design: .rounded))
            .foregroundStyle(colores.tenue)
            .fixedSize(horizontal: false, vertical: true)
    }

    private func mirar() { puestos = Set(DSi.Archivo.allCases.filter(\.esta)) }

    private func importar(_ urls: [URL]) {
        copiando = true
        mensajes = []
        Task {
            var textos: [String] = []
            for url in urls {
                let resultado = await Task.detached(priority: .userInitiated) { DSi.importar(url) }.value
                if case .puesto = resultado { continue }
                textos.append(url.lastPathComponent + ": " + resultado.texto)
            }
            mensajes = textos
            copiando = false
            mirar()
        }
    }
}

/// En la ficha de un juego de DS: con qué consola se abre (el tipo de consola de cada juego en Android).
struct SelectorDSi: View {
    let juego: Juego
    let colores: ColoresUI
    @State private var elegida: Bool
    private let obligada: Bool
    private let completa: Bool

    init(juego: Juego, colores: ColoresUI) {
        self.juego = juego
        self.colores = colores
        obligada = DSi.necesita(juego)
        completa = DSi.completa
        _elegida = State(initialValue: DSi.elegida(juego))
    }

    var body: some View {
        if obligada {
            Text(T(completa ? "Este juego se abre con la DSi." : DSi.faltan))
                .font(.system(size: 13, weight: .semibold, design: .rounded))
                .foregroundStyle(colores.tenue)
                .fixedSize(horizontal: false, vertical: true)
                .frame(maxWidth: .infinity, alignment: .leading)
        } else if completa {
            Toggle(T("Abrir con la DSi"), isOn: $elegida)
                .onChange(of: elegida) { _, si in DSi.elegir(si, juego) }
        }
    }
}

extension DSi {
    static let faltan = "Este juego es de DSi. Añade antes los archivos de tu DSi en Ajustes → Consola DS."
}
