import SwiftUI

/// Las carcasas que no van dentro de la app. Se piden a Apple (On-Demand Resources) al elegirlas, y se copian a la carpeta de la app
/// para que sigan ahí sin internet. scripts/separar_carcasas.py decide cuáles son.
///
/// Apple recomienda cambiar On-Demand Resources por Background Assets, que necesita iOS 26: solo habría que cambiar `bajar`.
@MainActor
final class DescargasCarcasas: ObservableObject {
    static let shared = DescargasCarcasas()

    @Published private(set) var bajando: Set<String> = []
    /// La última que no se pudo descargar
    @Published private(set) var fallida: String?
    /// Cambia al terminar una, para que las vistas la busquen otra vez
    @Published private(set) var terminadas = 0

    static let avisoFallo = "No se ha podido descargar la carcasa. Comprueba que tienes internet y tócala otra vez."

    private var tareas: [String: Task<Bool, Never>] = [:]

    /// La versión de cada carcasa que se descarga. Si cambia su dibujo, cambia y se vuelve a pedir.
    nonisolated static let versiones: [String: String] = {
        guard let url = Bundle.main.url(forResource: "descargas", withExtension: "json", subdirectory: "Carcasas"),
              let datos = try? Data(contentsOf: url) else { return [:] }
        return (try? JSONDecoder().decode([String: String].self, from: datos)) ?? [:]
    }()

    private nonisolated static let raiz: URL = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
        .appendingPathComponent("emusoto/carcasas", isDirectory: true)

    private nonisolated static func carpeta(_ tema: String) -> URL? {
        versiones[tema].map { raiz.appendingPathComponent("\(tema)-\($0)", isDirectory: true) }
    }

    /// Si se puede usar ya: va dentro de la app o está descargada.
    nonisolated static func lista(_ tema: String) -> Bool {
        guard let suya = carpeta(tema) else { return true }
        return FileManager.default.fileExists(atPath: suya.path)
    }

    /// Un dibujo de carcasa, esté dentro de la app o descargado. `carpeta` es Carcasas, Carcasas/fondo o Carcasas/piezas.
    nonisolated static func dibujo(_ nombre: String, carpeta: String) -> URL? {
        if let url = Bundle.main.url(forResource: nombre, withExtension: "webp", subdirectory: carpeta) { return url }
        guard let tema = nombre.split(separator: "-").last, let suya = Self.carpeta(String(tema)) else { return nil }
        let dentro = carpeta.split(separator: "/").dropFirst().joined(separator: "/")
        let url = (dentro.isEmpty ? suya : suya.appendingPathComponent(dentro, isDirectory: true)).appendingPathComponent("\(nombre).webp")
        return FileManager.default.fileExists(atPath: url.path) ? url : nil
    }

    /// La descarga si hace falta. false si no se ha podido (sin internet, por ejemplo).
    @discardableResult
    func traer(_ tema: String) async -> Bool {
        if Self.lista(tema) { return true }
        if let tarea = tareas[tema] { return await tarea.value }
        if fallida == tema { fallida = nil }
        bajando.insert(tema)
        let tarea = Task { await Self.bajar(tema) }
        tareas[tema] = tarea
        let bien = await tarea.value
        tareas[tema] = nil
        bajando.remove(tema)
        if bien { terminadas += 1 } else { fallida = tema }
        return bien
    }

    private nonisolated static func bajar(_ tema: String) async -> Bool {
        guard let destino = carpeta(tema) else { return true }
        let peticion = NSBundleResourceRequest(tags: ["carcasa-\(tema)"])
        peticion.loadingPriority = NSBundleResourceRequestLoadingPriorityUrgent
        do {
            try await peticion.beginAccessingResources()
            defer { peticion.endAccessingResources() }
            let archivos = FileManager.default
            guard let origen = peticion.bundle.url(forResource: "Carcasa-\(tema)", withExtension: nil) else { return false }
            try archivos.createDirectory(at: raiz, withIntermediateDirectories: true)
            var suya = raiz
            var valores = URLResourceValues()
            valores.isExcludedFromBackup = true
            try? suya.setResourceValues(valores)
            // Primero con otro nombre: si se corta a medias, no parece que esté entera
            let parcial = raiz.appendingPathComponent("parcial-\(tema)", isDirectory: true)
            try? archivos.removeItem(at: parcial)
            try archivos.copyItem(at: origen, to: parcial)
            for vieja in (try? archivos.contentsOfDirectory(at: raiz, includingPropertiesForKeys: nil)) ?? []
            where vieja.lastPathComponent.hasPrefix("\(tema)-") {
                try? archivos.removeItem(at: vieja)
            }
            try archivos.moveItem(at: parcial, to: destino)
            return true
        } catch {
            return false
        }
    }
}

/// Encima de la miniatura de una carcasa: si hay que descargarla o se está descargando.
struct EstadoDescarga: View {
    let tema: String
    @ObservedObject private var descargas = DescargasCarcasas.shared

    var body: some View {
        if descargas.bajando.contains(tema) {
            ProgressView().tint(.white)
                .padding(8)
                .background(Circle().fill(Color.black.opacity(0.6)))
        } else if !DescargasCarcasas.lista(tema) {
            Image(systemName: "arrow.down.circle.fill")
                .font(.system(size: 20, weight: .bold))
                .foregroundStyle(.white, .black.opacity(0.6))
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .bottomTrailing)
                .accessibilityLabel(Text(T("Se descarga al elegirla")))
        }
    }
}
