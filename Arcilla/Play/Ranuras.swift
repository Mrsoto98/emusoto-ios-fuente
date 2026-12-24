import SwiftUI
import UIKit

/// Momentos guardados de un juego: la ranura 0 es la «Rápida» (se guarda sola al salir) y luego 1 a 7.
/// Van en Archivos → emusoto → Partidas → Momentos → <tipo de archivo> → <juego>, cada uno con su foto.
struct Ranura: Identifiable {
    let numero: Int
    let estado: URL
    let foto: URL
    var id: Int { numero }
    /// Por dónde iban los logros a medias. Lo escribe EmuLogros al lado del momento, y puede no estar
    var logros: URL { estado.appendingPathExtension("logros") }

    var existe: Bool { FileManager.default.fileExists(atPath: estado.path) }

    var fecha: Date? {
        (try? FileManager.default.attributesOfItem(atPath: estado.path))?[.modificationDate] as? Date
    }

    var nombre: String {
        switch numero {
        case 0: T("Rápida")
        case Momentos.anterior: T("Antes de empezar de nuevo")
        default: String(format: T("Ranura %d"), numero)
        }
    }
}

enum Momentos {
    static let ultima = 7
    /// Lo que había en la «Rápida» antes de empezar el juego desde el principio. Solo se puede cargar
    static let anterior = 9

    static func carpeta(_ juego: Juego) -> URL {
        let todos = FileManager.default.urls(for: .documentDirectory, in: .userDomainMask)[0]
            .appendingPathComponent("Partidas/Momentos", isDirectory: true)
        // Aparte por tipo de archivo: el mismo juego puede estar en dos consolas
        let suya = todos.appendingPathComponent("\(juego.url.pathExtension.lowercased())/\(juego.nombre)", isDirectory: true)
        Juegos.traerAntiguo(todos.appendingPathComponent(juego.nombre, isDirectory: true), a: suya, de: juego)
        return suya
    }

    static func ranuras(_ juego: Juego) -> [Ranura] {
        let c = carpeta(juego)
        return (Array(0...ultima) + [anterior]).map {
            Ranura(numero: $0, estado: c.appendingPathComponent("\($0).state"), foto: c.appendingPathComponent("\($0).png"))
        }.filter { $0.numero != anterior || $0.existe }
    }

    /// Antes de empezar desde el principio, que pronto guarda encima de la «Rápida».
    static func guardarAnterior(_ juego: Juego) {
        let r = rapida(juego)
        guard r.existe else { return }
        let c = carpeta(juego)
        for (origen, destino) in [(r.estado, "\(anterior).state"), (r.foto, "\(anterior).png"), (r.logros, "\(anterior).state.logros")] {
            let url = c.appendingPathComponent(destino)
            try? FileManager.default.removeItem(at: url)
            try? FileManager.default.copyItem(at: origen, to: url)
        }
    }

    static func rapida(_ juego: Juego) -> Ranura { ranuras(juego)[0] }

    /// Lo que se guarda dentro del juego (lo escribe EmuCore, que usa esta misma ruta)
    private static func memoria(_ juego: Juego) -> URL {
        FileManager.default.urls(for: .documentDirectory, in: .userDomainMask)[0]
            .appendingPathComponent("Partidas/\(juego.url.pathExtension.lowercased())/\(juego.nombre).srm")
    }

    /// Hay un momento al que volver.
    static func sePuedeSeguir(_ juego: Juego) -> Bool {
        guard let momento = rapida(juego).fecha else { return false }
        // iOS cerró la app con este juego abierto y sin haber llegado a guardar: el momento es de una partida anterior
        let d = UserDefaults.standard
        if juego.consola.conGPU, d.string(forKey: claveAbierto) == juego.url.lastPathComponent,
           let abierto = d.object(forKey: claveAbiertoDesde) as? Date, momento < abierto { return false }
        // Si la app se cerró a medias, lo guardado dentro del juego puede ser más nuevo: volver atrás lo borraría
        let guardado = (try? FileManager.default.attributesOfItem(atPath: memoria(juego).path))?[.modificationDate] as? Date
        return guardado.map { $0.timeIntervalSince(momento) < 10 } ?? true
    }

    private static let claveAbierto = "juegoAbierto"
    private static let claveAbiertoDesde = "juegoAbiertoDesde"

    /// La 3DS y la PSP escriben solas lo que se guarda dentro del juego. Así se sabe si el momento es de esta vez.
    static func apuntarAbierto(_ juego: Juego) {
        UserDefaults.standard.set(juego.url.lastPathComponent, forKey: claveAbierto)
        UserDefaults.standard.set(Date(), forKey: claveAbiertoDesde)
    }

    static func apuntarCerrado() { UserDefaults.standard.removeObject(forKey: claveAbierto) }

    static func borrar(_ r: Ranura) {
        try? FileManager.default.removeItem(at: r.estado)
        try? FileManager.default.removeItem(at: r.foto)
        try? FileManager.default.removeItem(at: r.logros)
    }

    /// Foto de la pantalla de arriba del juego.
    @MainActor
    static func foto(de zona: CGRect, escala: CGFloat = 1) -> UIImage? {
        guard zona.width > 0,
              let ventana = UIApplication.shared.connectedScenes
                .compactMap({ ($0 as? UIWindowScene)?.keyWindow }).first else { return nil }
        let formato = UIGraphicsImageRendererFormat()
        formato.scale = escala
        let foto = UIGraphicsImageRenderer(size: zona.size, format: formato).image { _ in
            ventana.drawHierarchy(in: CGRect(x: -zona.minX, y: -zona.minY, width: ventana.bounds.width, height: ventana.bounds.height),
                                  afterScreenUpdates: false)
        }
        return foto
    }
}

/// Las ranuras para guardar o cargar, dentro del menú.
struct PanelRanuras: View {
    let juego: Juego
    let guardando: Bool
    let alElegir: (Ranura) -> Void
    let alVolver: () -> Void
    @State private var ranuras: [Ranura] = []
    @State private var borrando: Int?

    var body: some View {
        PanelJuego(titulo: guardando ? "¿Dónde guardo?" : "¿Qué cargo?", alto: 540, alVolver: alVolver) { colores in
            ScrollView {
                LazyVGrid(columns: [GridItem(.adaptive(minimum: 130), spacing: 10)], spacing: 10) {
                    ForEach(ranuras.filter { !guardando || $0.numero != Momentos.anterior }) { r in tarjeta(r, colores) }
                }
            }
        }
        .onAppear { ranuras = Momentos.ranuras(juego) }
    }

    private func tarjeta(_ r: Ranura, _ colores: ColoresUI) -> some View {
        let existe = r.existe
        let activa = guardando || existe
        return VStack(alignment: .leading, spacing: 4) {
            ZStack {
                Color(hex: 0x14111E)
                if existe, let foto = UIImage(contentsOfFile: r.foto.path) {
                    Image(uiImage: foto).resizable().scaledToFill()
                } else {
                    Text(T(existe ? "Sin foto" : "Vacía"))
                        .font(.system(size: 12, weight: .bold, design: .rounded))
                        .foregroundStyle(Tinta.cream.opacity(0.5))
                }
            }
            .frame(height: 78)
            .clipShape(RoundedRectangle(cornerRadius: 10))
            HStack {
                VStack(alignment: .leading, spacing: 1) {
                    Text(r.nombre).font(.system(size: 13, weight: .heavy, design: .rounded))
                    if existe, let fecha = r.fecha {
                        Text(fecha.formatted(date: .abbreviated, time: .shortened))
                            .font(.system(size: 10, weight: .semibold, design: .rounded))
                            .foregroundStyle(colores.tenue)
                    }
                }
                Spacer(minLength: 0)
                if existe {
                    Text(T(borrando == r.numero ? "Toca otra vez" : "✕"))
                        .font(.system(size: 11, weight: .heavy, design: .rounded))
                        .padding(.horizontal, 7)
                        .padding(.vertical, 4)
                        .foregroundStyle(borrando == r.numero ? Color.white : colores.tenue)
                        .background(Capsule().fill(borrando == r.numero ? Color(hex: 0xC4404F) : colores.borde.opacity(0.45)))
                        .onTapGesture {
                            if borrando == r.numero {
                                Momentos.borrar(r)
                                borrando = nil
                                ranuras = Momentos.ranuras(juego)
                            } else {
                                borrando = r.numero
                            }
                        }
                }
            }
        }
        .padding(8)
        .tarjetaArcilla(colores)
        .opacity(activa ? 1 : 0.45)
        .onTapGesture {
            guard activa else { return }
            Vibracion.toque()
            alElegir(r)
        }
    }
}
