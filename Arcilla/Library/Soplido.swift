import AVFoundation
import SwiftUI
import UIKit
import WebKit

/// Al abrir un juego, su cartucho se acerca lleno de polvo, el jugador lo sopla y entra en la consola (BlowCartridge.kt en Android).
/// Es una página con gráficos 3D, la misma en las dos apps: arte/soplido/LEEME.md de emesoto, que también dice lo que se cuentan ella y la app.
enum Soplido {
    nonisolated static let clave = "soplidoGBA"
    /// La página no funciona en este móvil: se juega sin animación hasta que se vuelva a abrir la app
    static var falla = false

    /// Si no, el cartucho entra directamente en la consola
    static var seSopla: Bool {
        get { UserDefaults.standard.object(forKey: clave) as? Bool ?? true }
        set { UserDefaults.standard.set(newValue, forKey: clave) }
    }
}

/// Desde dónde sale el cartucho, en la pantalla. nil: del centro
struct SitioSoplido {
    let cartucho: CGRect?
}

/// La partida, con la animación delante si toca.
struct PartidaConSoplido<P: View>: View {
    let juego: Juego
    let sitio: SitioSoplido?
    let marco: String
    @ViewBuilder let partida: () -> P
    let alCancelar: () -> Void

    @Environment(\.scenePhase) private var fase
    @State private var acabado = false
    /// La última imagen de la animación se queda hasta que el juego está colocado debajo
    @State private var tapado = true

    var body: some View {
        ZStack {
            if sitio == nil || acabado { partida() }
            if let sitio, tapado {
                VistaSoplido(juego: juego, sitio: sitio, marco: marco) {
                    guard !acabado else { return }
                    acabado = true
                    withAnimation(.easeOut(duration: 0.25).delay(0.15)) { tapado = false }
                }
                .ignoresSafeArea()
                .allowsHitTesting(!acabado)
                .transition(.opacity)
            }
        }
        .statusBarHidden(true)
        .persistentSystemOverlays(.hidden)
        .presentationBackground { if sitio == nil { Color.black } else { Color.clear } }
        .onChange(of: fase) { _, nueva in
            if sitio != nil, !acabado, nueva == .background { alCancelar() }
        }
    }
}

private struct VistaSoplido: UIViewRepresentable {
    let juego: Juego
    let sitio: SitioSoplido
    let marco: String
    let alAcabar: () -> Void

    func makeUIView(context: Context) -> EscenaSoplido { EscenaSoplido(juego: juego, sitio: sitio, marco: marco, alAcabar: alAcabar) }

    func updateUIView(_ vista: EscenaSoplido, context: Context) {}

    static func dismantleUIView(_ vista: EscenaSoplido, coordinator: ()) { vista.cerrar() }
}

/// La página, y lo que ella no puede hacer: el micrófono, los sonidos, la vibración y el dibujo de la consola.
@MainActor
private final class EscenaSoplido: UIView, WKNavigationDelegate {
    private static let pagina = "soplido://app/index.html"
    /// Lo que se espera a que la página esté lista
    private static let espera: TimeInterval = 4.5

    private let juego: Juego
    private let sitio: SitioSoplido
    private let marco: String
    private let alAcabar: () -> Void
    private let archivos = ArchivosSoplido()
    private let sonido = SonidoSoplido()
    private let velo = UIView()
    private var web: WKWebView?
    private var fotografo: UIViewController?
    private let seSopla = Soplido.seSopla
    private var conMicro = false
    private var empezado = false
    private var cargada = false
    private var preparada = false
    /// La consola ya dibujada, mientras la página no puede recibirla
    private var consolaPendiente: [String: Any]?
    private var lista = false
    private var acabado = false

    init(juego: Juego, sitio: SitioSoplido, marco: String, alAcabar: @escaping () -> Void) {
        self.juego = juego
        self.sitio = sitio
        self.marco = Marcos.valido(marco)
        self.alAcabar = alAcabar
        super.init(frame: .zero)
        backgroundColor = .clear
        velo.backgroundColor = UIColor(red: 0.1, green: 0.07, blue: 0.21, alpha: 1)
        velo.alpha = 0
        addSubview(velo)
    }

    required init?(coder: NSCoder) { nil }

    override func layoutSubviews() {
        super.layoutSubviews()
        velo.frame = bounds
        web?.frame = bounds
        guard !empezado, window != nil, bounds.width > 0 else { return }
        empezado = true
        // Mientras se prepara la página, la pantalla ya responde
        UIView.animate(withDuration: 0.5) { self.velo.alpha = 0.45 }
        dibujarConsola()
        guard seSopla else { return cargar(conMicro: false) }
        Task { [weak self] in
            // La primera vez sale la pregunta de iOS. Sin permiso, el polvo se va solo
            let si = await Preferencias.pedirMicro()
            self?.cargar(conMicro: si)
        }
    }

    private func cargar(conMicro: Bool) {
        guard !acabado else { return }
        self.conMicro = conMicro
        let ajustes = WKWebViewConfiguration()
        ajustes.setURLSchemeHandler(archivos, forURLScheme: "soplido")
        ajustes.userContentController.add(MensajesSoplido(self), name: "soplido")
        let nueva = WKWebView(frame: bounds, configuration: ajustes)
        nueva.isOpaque = false
        nueva.backgroundColor = .clear
        nueva.scrollView.backgroundColor = .clear
        nueva.scrollView.isScrollEnabled = false
        nueva.scrollView.contentInsetAdjustmentBehavior = .never
        nueva.navigationDelegate = self
        nueva.alpha = 0
        addSubview(nueva)
        web = nueva
        guard let url = URL(string: Self.pagina) else { return fallar() }
        nueva.load(URLRequest(url: url))
        DispatchQueue.main.asyncAfter(deadline: .now() + Self.espera) { [weak self] in
            guard let self, !self.lista else { return }
            self.fallar()
        }
    }

    func cerrar() {
        acabado = true
        sonido.acabar()
        quitarFotografo()
        web?.configuration.userContentController.removeScriptMessageHandler(forName: "soplido")
        web?.navigationDelegate = nil
        web?.removeFromSuperview()
        web = nil
    }

    private func acabar() {
        guard !acabado else { return }
        acabado = true
        sonido.dejarDeEscuchar()
        alAcabar()
    }

    private func fallar() {
        guard !acabado else { return }
        Soplido.falla = true
        acabar()
    }

    fileprivate func recibir(_ nombre: String, _ dato: String) {
        guard !acabado else { return }
        switch nombre {
        case "cargada": preparar()
        case "lista": empezar()
        case "sonido": sonido.poner(dato)
        case "escucha":
            sonido.escuchar { [weak self] aire in self?.llamar("aire", "\(aire)") }
        case "limpio": sonido.dejarDeEscuchar()
        case "nosoplar":
            sonido.dejarDeEscuchar()
            Soplido.seSopla = false
        case "clic": Vibracion.toque()
        case "fin": acabar()
        case "fallo": fallar()
        default: break
        }
    }

    private func llamar(_ funcion: String, _ dato: String = "") {
        web?.evaluateJavaScript("\(funcion)(\(dato)); 0", completionHandler: nil)
    }

    private func llamar(_ funcion: String, _ datos: [String: Any]) {
        guard let json = try? JSONSerialization.data(withJSONObject: datos) else { return }
        llamar(funcion, String(decoding: json, as: UTF8.self))
    }

    private func preparar() {
        guard !cargada else { return }
        cargada = true
        let tipo = Marcos.consola(juego)
        let url = juego.url
        Task { [weak self] in
            let portada = await Task.detached(priority: .userInitiated) { Portadas.portada(de: url)?.pngData() }.value
            guard let self, !self.acabado else { return }
            self.archivos.imagenes["portada.png"] = portada
            let w = self.bounds.width, h = self.bounds.height
            let suyo = self.sitio.cartucho ?? CGRect(x: w * 0.325, y: h * 0.45 - w * 0.175, width: w * 0.35, height: w * 0.35)
            let color = ColorCarcasa.de(UserDefaults.standard.string(forKey: ClavesAspecto.color) ?? "")
            self.llamar("preparar", [
                "tipo": tipo,
                "marco": "marco-\(tipo)-\(self.marco).webp",
                "portada": portada == nil ? NSNull() : "portada.png",
                "color": String(format: "#%06x", color.base),
                "origen": [Double(suyo.midX / w), Double(suyo.midY / h), Double(min(suyo.width, suyo.height) / w)],
                "sonido": Preferencias.estaSilenciado ? false : "app",
                "micro": self.conMicro,
                "soplar": self.seSopla,
                "textos": ["sopla": T("¡Sopla!"), "acerca": T("Acércate al micrófono"), "limpio": T("¡Limpio!"), "saltar": T("Toca para saltar"),
                           "quitar": T("No volver a soplar"), "quitado": T("Hecho. Se cambia en Ajustes")],
            ] as [String: Any])
            self.preparada = true
            if let datos = self.consolaPendiente { self.llamar("consola", datos) }
        }
    }

    private func empezar() {
        guard !lista else { return }
        lista = true
        web?.alpha = 1
        llamar("empezar")
        UIView.animate(withDuration: 0.5) { self.velo.alpha = 0 }
    }

    // MARK: La consola

    /// Se dibuja con las mismas piezas que la partida, detrás de todo, mientras se carga la página, que no empieza sin ella: prepararla después pararía el cartucho a mitad del vuelo.
    private func dibujarConsola() {
        guard let window, bounds.width > 0 else { return }
        let partida = Partida(quieta: juego, tamano: bounds.size)
        let controlador = UIHostingController(rootView: partida)
        controlador.safeAreaRegions = []
        controlador.view.frame = window.bounds
        controlador.view.isUserInteractionEnabled = false
        controlador.view.accessibilityElementsHidden = true
        window.insertSubview(controlador.view, at: 0)
        controlador.view.layoutIfNeeded()
        fotografo = controlador
        let pantallas = partida.sitiosJuego
        // Un momento para que las imágenes de la carcasa lleguen a su sitio
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.3) { [weak self] in
            guard let self, !self.acabado, let vista = self.fotografo?.view else { return }
            let formato = UIGraphicsImageRendererFormat()
            formato.scale = min(1080 / min(vista.bounds.width, vista.bounds.height), UIScreen.main.scale)
            formato.opaque = true
            let foto = UIGraphicsImageRenderer(bounds: vista.bounds, format: formato).image { _ in
                vista.drawHierarchy(in: vista.bounds, afterScreenUpdates: true)
            }
            self.quitarFotografo()
            self.mandarConsola(foto, pantallas: pantallas, tamano: vista.bounds.size)
        }
    }

    private func quitarFotografo() {
        fotografo?.view.removeFromSuperview()
        fotografo = nil
    }

    private func mandarConsola(_ foto: UIImage, pantallas: [CGRect], tamano: CGSize) {
        let momento = Momentos.sePuedeSeguir(juego) ? Momentos.rapida(juego).foto : nil
        Task { [weak self] in
            let (imagen, color, dejada) = await Task.detached(priority: .userInitiated) {
                (foto.jpegData(compressionQuality: 0.9), Self.colorLados(foto), momento.flatMap { try? Data(contentsOf: $0) })
            }.value
            guard let self, !self.acabado else { return }
            self.archivos.imagenes["consola.jpg"] = imagen
            // Al dejar la partida solo se guarda la primera pantalla
            self.archivos.imagenes["momento.png"] = dejada
            var datos: [String: Any] = ["color": color, "fotos": dejada == nil ? [] : ["momento.png"]]
            if imagen != nil, !pantallas.isEmpty {
                datos["imagen"] = "consola.jpg"
                // El borde de la carcasa sigue las esquinas del móvil, y la consola también
                datos["esquina"] = Double(BordeCarcasa.esquina(tamano) / tamano.width)
                datos["pantallas"] = pantallas.map { r in
                    [Double(r.minX / tamano.width), Double(r.minY / tamano.height), Double(r.maxX / tamano.width), Double(r.maxY / tamano.height)]
                }
            }
            if self.preparada { self.llamar("consola", datos) } else { self.consolaPendiente = datos }
        }
    }

    /// Lo que hay junto a los bordes de la consola, para los lados que la foto no tiene.
    private nonisolated static func colorLados(_ foto: UIImage) -> String {
        let n = 100
        var puntos = [UInt8](repeating: 0, count: n * n * 4)
        guard let imagen = foto.cgImage,
              let lienzo = CGContext(data: &puntos, width: n, height: n, bitsPerComponent: 8, bytesPerRow: n * 4,
                                     space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else { return "#2a2833" }
        lienzo.draw(imagen, in: CGRect(x: 0, y: 0, width: n, height: n))
        var suma = [0, 0, 0]
        var cuantos = 0
        for y in 20..<80 {
            for x in [3, 4, 95, 96] {
                let i = (y * n + x) * 4
                // La pantalla, o una consola sin carcasa
                if max(puntos[i], puntos[i + 1], puntos[i + 2]) < 26 { continue }
                for c in 0..<3 { suma[c] += Int(puntos[i + c]) }
                cuantos += 1
            }
        }
        guard cuantos >= 40 else { return "#2a2833" }
        return String(format: "#%02x%02x%02x", suma[0] / cuantos, suma[1] / cuantos, suma[2] / cuantos)
    }

    func webView(_ webView: WKWebView, didFailProvisionalNavigation navigation: WKNavigation!, withError error: Error) { fallar() }

    func webViewWebContentProcessDidTerminate(_ webView: WKWebView) { fallar() }
}

/// La página guarda a quien recibe sus mensajes: así no se queda con la escena entera.
private final class MensajesSoplido: NSObject, WKScriptMessageHandler {
    private weak var escena: EscenaSoplido?

    init(_ escena: EscenaSoplido) { self.escena = escena }

    func userContentController(_ controller: WKUserContentController, didReceive message: WKScriptMessage) {
        guard let cuerpo = message.body as? [String: Any], let nombre = cuerpo["nombre"] as? String else { return }
        escena?.recibir(nombre, cuerpo["dato"].map { "\($0)" } ?? "")
    }
}

/// La página solo puede ver sus propios archivos y las imágenes del juego.
private final class ArchivosSoplido: NSObject, WKURLSchemeHandler {
    var imagenes: [String: Data] = [:]

    func webView(_ webView: WKWebView, start tarea: WKURLSchemeTask) {
        guard let url = tarea.request.url else { return }
        let nombre = url.lastPathComponent
        let datos = imagenes[nombre] ?? Bundle.main.url(forResource: nombre, withExtension: nil, subdirectory: "Soplido")
            .flatMap { try? Data(contentsOf: $0, options: .mappedIfSafe) }
        let tipo = switch url.pathExtension {
        case "html": "text/html; charset=utf-8"
        case "js": "text/javascript; charset=utf-8"
        case "webp": "image/webp"
        case "png": "image/png"
        case "jpg": "image/jpeg"
        case "woff2": "font/woff2"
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

/// Los sonidos de la animación y el micrófono, por turnos: iOS no deja cambiar de uno a otro sin prepararlo.
private final class SonidoSoplido {
    /// Encender el micrófono tarda: fuera del hilo principal, la animación no se para
    private let cola = DispatchQueue(label: "soplido.sonido")
    private var altavoz: AVAudioPlayer?
    private var motor: AVAudioEngine?

    func poner(_ nombre: String) {
        cola.async { [self] in
            guard let url = Bundle.main.url(forResource: nombre, withExtension: "mp3", subdirectory: "Soplido") else { return }
            if motor == nil { try? AVAudioSession.sharedInstance().setCategory(.playback) }
            altavoz = try? AVAudioPlayer(contentsOf: url)
            altavoz?.play()
        }
    }

    /// Dice cuánto se sopla, de 0 a 1. Soplar es un ruido fuerte y muy grave, no como una voz o la música.
    func escuchar(_ alSoplar: @escaping @MainActor (Float) -> Void) {
        cola.async { [self] in
            guard motor == nil else { return }
            let sesion = AVAudioSession.sharedInstance()
            do {
                try sesion.setCategory(.playAndRecord, mode: .default, options: [.defaultToSpeaker, .allowBluetoothA2DP])
                try? sesion.setAllowHapticsAndSystemSoundsDuringRecording(true)
                try sesion.setActive(true)
                let nuevo = AVAudioEngine()
                let formato = nuevo.inputNode.outputFormat(forBus: 0)
                guard formato.sampleRate > 0, formato.channelCount > 0 else { throw CancellationError() }
                let medidor = MedidorSoplido(frecuencia: Float(formato.sampleRate))
                nuevo.inputNode.installTap(onBus: 0, bufferSize: AVAudioFrameCount(formato.sampleRate / 25), format: formato) { trozo, _ in
                    guard let puntos = trozo.floatChannelData?[0] else { return }
                    let aire = medidor.medir(UnsafeBufferPointer(start: puntos, count: Int(trozo.frameLength)))
                    Task { @MainActor in alSoplar(aire) }
                }
                try nuevo.start()
                motor = nuevo
            } catch {
                // Sin micrófono, el polvo tiene que irse igual
                Task { @MainActor in alSoplar(0.8) }
            }
        }
    }

    func dejarDeEscuchar() {
        cola.async { [self] in
            guard let motor else { return }
            motor.inputNode.removeTap(onBus: 0)
            motor.stop()
            self.motor = nil
            try? AVAudioSession.sharedInstance().setCategory(.playback)
        }
    }

    func acabar() {
        dejarDeEscuchar()
        cola.async { [self] in
            altavoz?.stop()
            altavoz = nil
        }
    }
}

/// Las mismas cuentas que en Android (BlowMeter).
final class MedidorSoplido {
    /// Deja pasar lo que está por debajo de unos 350 Hz
    private let paso: Float
    private var grave: Float = 0
    private var centro: Float = 0
    private var fondo: Float = 0.01

    init(frecuencia: Float) { paso = 1 - exp(-2 * Float.pi * 350 / frecuencia) }

    func medir(_ puntos: UnsafeBufferPointer<Float>) -> Float {
        guard !puntos.isEmpty else { return 0 }
        var suma: Float = 0
        for punto in puntos {
            centro += (punto - centro) * 0.002
            grave += (punto - centro - grave) * paso
            suma += grave * grave
        }
        let nivel = (suma / Float(puntos.count)).squareRoot()
        // El ruido de la habitación sube despacio y baja deprisa
        fondo += (nivel - fondo) * (nivel < fondo ? 0.3 : 0.004)
        let umbral = max(0.02, min(fondo * 3.5, 0.08))
        return min(1, max(0, (nivel - umbral) / 0.1))
    }
}
