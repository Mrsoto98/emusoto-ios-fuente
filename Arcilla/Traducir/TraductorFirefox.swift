import CryptoKit
import Foundation
import UIKit
import WebKit

/// El traductor de Firefox, que trabaja en el propio móvil (FirefoxTranslator.kt en Android). Su motor está hecho para páginas
/// web, así que va dentro de una que no se ve. El diccionario del idioma se baja de Mozilla la primera vez (unos 25 MB).
@MainActor
final class TraductorFirefox: NSObject {
    enum Fallo: Error {
        /// No se ha podido bajar el diccionario
        case descarga
        /// Firefox no tiene ese idioma
        case sinIdioma
        /// iOS ha cerrado la página para liberar memoria, o ya no hace falta
        case cerrado
        case tarda
        case motor(String)
    }

    private nonisolated static let pagina = "traductor://app/"
    private nonisolated static let almacen = "https://storage.googleapis.com/moz-fx-translations-data--303e-prod-translations-data"
    private nonisolated static let vocabularios = ["vocab", "srcVocab", "trgVocab"]
    private static let espera = 60
    /// La carga de la página; las traducciones van del 1 en adelante
    private static let carga = 0

    private let carpeta: URL
    private var web: WKWebView?
    private var esperando: [Int: CheckedContinuation<[String], Error>] = [:]
    private var ultimo = 0
    var abierto: Bool { web != nil }

    private init(_ carpeta: URL) { self.carpeta = carpeta }

    static func abrir(_ idioma: String, alDescargar: @MainActor () -> Void) async throws -> TraductorFirefox {
        let carpeta = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
            .appendingPathComponent("Traductor/\(idioma)", isDirectory: true)
        if !FileManager.default.fileExists(atPath: carpeta.appendingPathComponent("model").path) {
            alDescargar()
            try await descargar(idioma, en: carpeta)
        }
        let nuevo = TraductorFirefox(carpeta)
        do {
            try Task.checkCancellation()
            try await nuevo.cargar()
        } catch {
            nuevo.cerrar()
            throw error
        }
        return nuevo
    }

    /// Gasta mucha memoria: se cierra cuando no hace falta
    func cerrar() {
        web?.configuration.userContentController.removeScriptMessageHandler(forName: "app")
        web?.navigationDelegate = nil
        web?.removeFromSuperview()
        web = nil
        fallarTodo(Fallo.cerrado)
    }

    func traducir(_ textos: [String]) async throws -> [String] {
        guard abierto else { throw Fallo.cerrado }
        ultimo += 1
        let id = ultimo
        guard let datos = try? JSONSerialization.data(withJSONObject: textos), let lista = String(data: datos, encoding: .utf8) else {
            throw Fallo.motor("texto")
        }
        // En JavaScript estos dos acaban la línea, aunque vayan entre comillas
        let segura = lista.replacingOccurrences(of: "\u{2028}", with: " ").replacingOccurrences(of: "\u{2029}", with: " ")
        let hechas = try await respuesta(id) { $0.evaluateJavaScript("translate(\(id), \(segura)); 0", completionHandler: nil) }
        guard hechas.count == textos.count else { throw Fallo.motor("respuesta") }
        return hechas
    }

    private func cargar() async throws {
        let ajustes = WKWebViewConfiguration()
        ajustes.setURLSchemeHandler(ArchivosTraductor(carpeta), forURLScheme: "traductor")
        ajustes.userContentController.add(MensajesTraductor(self), name: "app")
        ajustes.userContentController.addUserScript(WKUserScript(source: """
            window.app = {
                onLoaded: error => webkit.messageHandlers.app.postMessage({ id: \(Self.carga), textos: '[]', error }),
                onTranslated: (id, textos, error) => webkit.messageHandlers.app.postMessage({ id, textos, error }),
            };
            """, injectionTime: .atDocumentStart, forMainFrameOnly: true))
        let nueva = WKWebView(frame: CGRect(x: 0, y: 0, width: 1, height: 1), configuration: ajustes)
        nueva.navigationDelegate = self
        nueva.isUserInteractionEnabled = false
        nueva.accessibilityElementsHidden = true
        nueva.alpha = 0.02
        // Fuera de la ventana, iOS la deja dormida
        UIApplication.shared.connectedScenes.compactMap { ($0 as? UIWindowScene)?.keyWindow }.first?.insertSubview(nueva, at: 0)
        web = nueva
        _ = try await respuesta(Self.carga) { web in
            guard let url = URL(string: Self.pagina + "index.html") else { return }
            web.load(URLRequest(url: url))
        }
    }

    private func respuesta(_ id: Int, _ pedir: (WKWebView) -> Void) async throws -> [String] {
        guard let web else { throw Fallo.cerrado }
        return try await withCheckedThrowingContinuation { sigue in
            esperando[id] = sigue
            pedir(web)
            Task { [weak self] in
                // De segundo en segundo: con la app en segundo plano el tiempo no cuenta
                for _ in 0..<Self.espera {
                    try? await Task.sleep(nanoseconds: 1_000_000_000)
                    guard let self, self.esperando[id] != nil else { return }
                }
                self?.acabar(id, .failure(Fallo.tarda))
            }
        }
    }

    fileprivate func recibir(_ mensaje: [String: Any]) {
        guard let id = (mensaje["id"] as? NSNumber)?.intValue else { return }
        if let error = mensaje["error"] as? String {
            acabar(id, .failure(Fallo.motor(error)))
        } else if let texto = mensaje["textos"] as? String, let lista = try? JSONSerialization.jsonObject(with: Data(texto.utf8)) as? [String] {
            acabar(id, .success(lista))
        } else {
            acabar(id, .failure(Fallo.motor("respuesta")))
        }
    }

    private func acabar(_ id: Int, _ resultado: Result<[String], Error>) { esperando.removeValue(forKey: id)?.resume(with: resultado) }

    private func fallarTodo(_ error: Error) {
        let todos = esperando
        esperando = [:]
        todos.values.forEach { $0.resume(throwing: error) }
    }

    // MARK: El diccionario

    private struct Catalogo: Decodable {
        struct Archivo: Decodable {
            let path: String
            let uncompressedHash: String?
        }

        struct Modelo: Decodable {
            let releaseStatus: String?
            let files: [String: Archivo]
        }

        let models: [String: [Modelo]]
    }

    private nonisolated static func descargar(_ idioma: String, en carpeta: URL) async throws {
        let catalogo = try JSONDecoder().decode(Catalogo.self, from: Data(contentsOf: try await bajar("db/models.json")))
        let modelo = catalogo.models["en-\(idioma)"]?.first {
            guard let estado = $0.releaseStatus else { return false }
            return estado.hasPrefix("Release") && !estado.contains("Desktop")
        }
        guard let modelo else { throw Fallo.sinIdioma }
        let fm = FileManager.default
        try fm.createDirectory(at: carpeta, withIntermediateDirectories: true)
        // Se puede volver a bajar: no hace falta en la copia de iCloud
        var sinCopia = URLResourceValues()
        sinCopia.isExcludedFromBackup = true
        var sitio = carpeta
        try? sitio.setResourceValues(sinCopia)
        // El modelo va el último, porque es el que dice que está todo
        for nombre in vocabularios + ["lexicalShortlist", "model"] {
            guard let archivo = modelo.files[nombre] else { continue }
            try Task.checkCancellation()
            let bajado = try await bajar(archivo.path)
            defer { try? fm.removeItem(at: bajado) }
            let parte = carpeta.appendingPathComponent("\(nombre).parte")
            guard EmuGzipDescomprimir(bajado.path, parte.path) else { throw Fallo.descarga }
            if let huella = archivo.uncompressedHash, !huella.isEmpty {
                let datos = try Data(contentsOf: parte, options: .mappedIfSafe)
                guard SHA256.hash(data: datos).map({ String(format: "%02x", $0) }).joined() == huella else { throw Fallo.descarga }
            }
            let destino = carpeta.appendingPathComponent(nombre)
            try? fm.removeItem(at: destino)
            try fm.moveItem(at: parte, to: destino)
        }
    }

    private nonisolated static func bajar(_ ruta: String) async throws -> URL {
        guard let url = URL(string: "\(almacen)/\(ruta)") else { throw Fallo.descarga }
        let (archivo, respuesta) = try await URLSession.shared.download(from: url)
        guard (respuesta as? HTTPURLResponse)?.statusCode == 200 else {
            try? FileManager.default.removeItem(at: archivo)
            throw Fallo.descarga
        }
        return archivo
    }
}

extension TraductorFirefox: WKNavigationDelegate {
    func webView(_ webView: WKWebView, didFinish navigation: WKNavigation!) {
        let hay = Self.vocabularios.filter { FileManager.default.fileExists(atPath: carpeta.appendingPathComponent($0).path) }
        webView.evaluateJavaScript("load([\(hay.map { "'\($0)'" }.joined(separator: ","))]); 0", completionHandler: nil)
    }

    func webView(_ webView: WKWebView, didFailProvisionalNavigation navigation: WKNavigation!, withError error: Error) {
        fallarTodo(Fallo.motor("pagina"))
    }

    func webViewWebContentProcessDidTerminate(_ webView: WKWebView) { cerrar() }
}

/// La página guarda a quien recibe sus mensajes: así no se queda con el traductor entero.
private final class MensajesTraductor: NSObject, WKScriptMessageHandler {
    private weak var traductor: TraductorFirefox?

    init(_ traductor: TraductorFirefox) { self.traductor = traductor }

    func userContentController(_ controller: WKUserContentController, didReceive message: WKScriptMessage) {
        guard let cuerpo = message.body as? [String: Any] else { return }
        traductor?.recibir(cuerpo)
    }
}

/// La página solo puede ver sus propios archivos y los del diccionario.
private final class ArchivosTraductor: NSObject, WKURLSchemeHandler {
    private let carpeta: URL

    init(_ carpeta: URL) { self.carpeta = carpeta }

    func webView(_ webView: WKWebView, start tarea: WKURLSchemeTask) {
        guard let url = tarea.request.url else { return }
        let nombre = url.lastPathComponent
        let archivo = url.pathComponents.contains("model") && url.pathComponents.count > 2
            ? carpeta.appendingPathComponent(nombre)
            : Bundle.main.url(forResource: nombre, withExtension: nil, subdirectory: "Traductor")
        let datos = archivo.flatMap { try? Data(contentsOf: $0, options: .mappedIfSafe) }
        let tipo = switch url.pathExtension {
        case "html": "text/html; charset=utf-8"
        case "js": "text/javascript; charset=utf-8"
        case "wasm": "application/wasm"
        default: "application/octet-stream"
        }
        let cabeceras = ["Content-Type": tipo, "Content-Length": "\(datos?.count ?? 0)", "Access-Control-Allow-Origin": "*"]
        guard let respuesta = HTTPURLResponse(url: url, statusCode: datos == nil ? 404 : 200, httpVersion: "HTTP/1.1", headerFields: cabeceras) else { return }
        tarea.didReceive(respuesta)
        if let datos { tarea.didReceive(datos) }
        tarea.didFinish()
    }

    // Todo se contesta de una vez: no queda nada que parar
    func webView(_ webView: WKWebView, stop tarea: WKURLSchemeTask) {}
}
