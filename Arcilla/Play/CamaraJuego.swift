import Accelerate
import AVFoundation
import ImageIO
import PhotosUI
import SwiftUI
import Vision

/// Lo que ven las cámaras de la 3DS: imágenes de la galería, como un código QR, o las cámaras del iPhone (RetroCamera en Android).
/// Se puede cambiar mientras se juega.
@MainActor
final class CamaraJuego: ObservableObject {
    enum Fuente: Equatable { case nada, trasera, delantera, imagen(Int) }

    /// Una imagen elegida, o uno de los códigos que lleva. Entera está en un archivo: con un juego de 3DS abierto, la memoria hace falta
    struct Imagen: Identifiable {
        let id = UUID()
        let archivo: URL
        /// Dónde está el código QR. nil: se ve toda la imagen
        let codigo: CGRect?
        let miniatura: UIImage
    }

    @Published private(set) var fuente = Fuente.nada
    @Published private(set) var imagenes: [Imagen] = []
    @Published private(set) var problema: String?

    private let captura = CapturaMovil()
    /// Lo último que se ha pedido: lo de antes, si aún se estaba abriendo, ya no vale
    private var pedido = 0
    private static var carpeta: URL { FileManager.default.temporaryDirectory.appendingPathComponent("camara", isDirectory: true) }
    private static let ladoMiniatura = 200
    /// El doble de lo que ven las cámaras de la consola
    private static let ladoImagen = 1280
    /// Para encontrar los códigos y recortarlos
    private static let ladoBusqueda = 2048
    private static let mala = "Esa imagen no se puede abrir. Prueba con otra."

    func abrir(_ elegidas: [PhotosPickerItem]) {
        guard !elegidas.isEmpty else { return }
        problema = nil
        pedido += 1
        let este = pedido
        Task {
            let carpeta = Self.carpeta.appendingPathComponent(UUID().uuidString, isDirectory: true)
            var nuevas: [Imagen] = []
            let lado = Self.ladoMiniatura
            let ladoBusqueda = Self.ladoBusqueda
            for (numero, elegida) in elegidas.enumerated() {
                guard let datos = try? await elegida.loadTransferable(type: Data.self) else { continue }
                let archivo = carpeta.appendingPathComponent("\(numero)")
                nuevas += await Task.detached(priority: .userInitiated) { () -> [Imagen] in
                    try? FileManager.default.createDirectory(at: carpeta, withIntermediateDirectories: true)
                    guard (try? datos.write(to: archivo)) != nil, let entera = Self.leer(archivo, lado: ladoBusqueda) else { return [] }
                    let codigos: [(zona: CGRect, imagen: CGImage)] = Self.codigos(entera).compactMap { zona in entera.cropping(to: zona).map { (zona, $0) } }
                    if codigos.isEmpty {
                        return Self.leer(archivo, lado: lado).map { [Imagen(archivo: archivo, codigo: nil, miniatura: UIImage(cgImage: $0))] } ?? []
                    }
                    return codigos.map { Imagen(archivo: archivo, codigo: $0.zona, miniatura: UIImage(cgImage: Self.reducida($0.imagen, lado: lado))) }
                }.value
            }
            guard este == pedido else { return }
            if nuevas.isEmpty {
                problema = T(Self.mala)
                return
            }
            if let vieja = imagenes.first?.archivo.deletingLastPathComponent() { try? FileManager.default.removeItem(at: vieja) }
            imagenes = nuevas
            mostrar(0)
        }
    }

    func mostrar(_ cual: Int) {
        guard imagenes.indices.contains(cual) else { return }
        problema = nil
        pedido += 1
        let este = pedido
        let archivo = imagenes[cual].archivo
        let codigo = imagenes[cual].codigo
        let lado = codigo == nil ? Self.ladoImagen : Self.ladoBusqueda
        Task {
            let lista: (pixeles: Data, ancho: Int, alto: Int)? = await Task.detached(priority: .userInitiated) {
                guard let entera = Self.leer(archivo, lado: lado) else { return nil }
                guard let codigo else { return Self.sobreBlanco(entera) }
                return entera.cropping(to: codigo).flatMap(Self.sobreBlanco)
            }.value
            guard este == pedido else { return }
            guard let lista else {
                problema = T(Self.mala)
                return
            }
            captura.parar()
            fuente = .imagen(cual)
            EmuCore.shared.ponerCamara(lista.pixeles, ancho: lista.ancho, alto: lista.alto, llenar: false)
        }
    }

    func usarMovil(_ cual: Fuente) {
        problema = nil
        pedido += 1
        let este = pedido
        Task {
            guard await AVCaptureDevice.requestAccess(for: .video) else {
                problema = T("No hay permiso para usar la cámara. Puedes darlo en los ajustes del móvil.")
                return
            }
            guard este == pedido else { return }
            apagar()
            pedido = este
            fuente = cual
            let bien = await captura.empezar(delantera: cual == .delantera)
            guard este == pedido else { return }
            if !bien {
                apagar()
                problema = T("No se ha podido abrir la cámara.")
            }
        }
    }

    func apagar() {
        pedido += 1
        captura.parar()
        fuente = .nada
        EmuCore.shared.ponerCamara(nil, ancho: 0, alto: 0, llenar: false)
    }

    /// Al salir del juego.
    func cerrar() {
        apagar()
        imagenes = []
        try? FileManager.default.removeItem(at: Self.carpeta)
    }

    /// Las fotos son enormes, y pueden estar tumbadas.
    private nonisolated static func leer(_ archivo: URL, lado: Int) -> CGImage? {
        guard let origen = CGImageSourceCreateWithURL(archivo as CFURL, nil) else { return nil }
        let opciones: [CFString: Any] = [
            kCGImageSourceCreateThumbnailFromImageAlways: true,
            kCGImageSourceCreateThumbnailWithTransform: true,
            kCGImageSourceThumbnailMaxPixelSize: lado,
        ]
        return CGImageSourceCreateThumbnailAtIndex(origen, 0, opciones as CFDictionary)
    }

    /// Dónde están los códigos QR, de arriba abajo y de izquierda a derecha. En una captura pueden ser tan pequeños que la consola no los leería.
    private nonisolated static func codigos(_ imagen: CGImage) -> [CGRect] {
        let peticion = VNDetectBarcodesRequest()
        peticion.symbologies = [.qr]
        try? VNImageRequestHandler(cgImage: imagen, options: [:]).perform([peticion])
        let ancho = CGFloat(imagen.width)
        let alto = CGFloat(imagen.height)
        let todo = CGRect(x: 0, y: 0, width: ancho, height: alto)
        let zonas: [CGRect] = (peticion.results ?? []).map { hallado in
            // Vision cuenta desde abajo. Un poco más, para no perder el borde
            let r: CGRect = hallado.boundingBox
            let zona = CGRect(x: r.minX * ancho, y: (1 - r.maxY) * alto, width: r.width * ancho, height: r.height * alto)
            return zona.insetBy(dx: -zona.width * 0.02, dy: -zona.height * 0.02).integral.intersection(todo)
        }
        // Los de una fila nunca están justo a la misma altura
        var filas: [[CGRect]] = []
        for zona in zonas.sorted(by: { $0.midY < $1.midY }) {
            if let primera = filas.last?.first, zona.midY < primera.maxY { filas[filas.count - 1].append(zona) } else { filas.append([zona]) }
        }
        return filas.flatMap { fila in fila.sorted { $0.minX < $1.minX } }
    }

    private nonisolated static func reducida(_ imagen: CGImage, lado: Int) -> CGImage {
        let escala: CGFloat = CGFloat(lado) / CGFloat(max(imagen.width, imagen.height))
        guard escala < 1 else { return imagen }
        let tamano = CGSize(width: max(1, CGFloat(imagen.width) * escala), height: max(1, CGFloat(imagen.height) * escala))
        let formato = UIGraphicsImageRendererFormat()
        formato.scale = 1
        let dibujada = UIGraphicsImageRenderer(size: tamano, format: formato).image { _ in
            UIImage(cgImage: imagen).draw(in: CGRect(origin: .zero, size: tamano))
        }
        return dibujada.cgImage ?? imagen
    }

    /// Muchos códigos son transparentes, y negro sobre negro no se puede leer.
    private nonisolated static func sobreBlanco(_ imagen: CGImage) -> (pixeles: Data, ancho: Int, alto: Int)? {
        let ancho = imagen.width
        let alto = imagen.height
        var pixeles = Data(count: ancho * alto * 4)
        let bien: Bool = pixeles.withUnsafeMutableBytes { (memoria: UnsafeMutableRawBufferPointer) -> Bool in
            guard let lienzo = CGContext(data: memoria.baseAddress, width: ancho, height: alto, bitsPerComponent: 8, bytesPerRow: ancho * 4,
                                         space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else { return false }
            let todo = CGRect(x: 0, y: 0, width: ancho, height: alto)
            lienzo.setFillColor(UIColor.white.cgColor)
            lienzo.fill(todo)
            lienzo.draw(imagen, in: todo)
            return true
        }
        return bien ? (pixeles, ancho, alto) : nil
    }
}

/// Una cámara del iPhone, que le va dando al motor lo que ve.
private final class CapturaMovil: NSObject, AVCaptureVideoDataOutputSampleBufferDelegate {
    private static let ancho = 640
    private static let alto = 480

    private let cola = DispatchQueue(label: "camara")
    private let colaFotogramas = DispatchQueue(label: "camara.fotogramas")
    /// Solo en `cola`
    private var sesion: AVCaptureSession?
    /// Solo en `colaFotogramas`
    private var activa = false
    private var ultimo = 0.0
    private var orientacion = AVCaptureVideoOrientation.portrait
    private var reducida = Data(count: ancho * alto * 4)

    /// - Returns: false si no hay cámara o la tiene otra app
    func empezar(delantera: Bool) async -> Bool {
        colaFotogramas.sync { activa = true }
        return await withCheckedContinuation { sigue in
            cola.async { sigue.resume(returning: self.abrir(delantera)) }
        }
    }

    private func abrir(_ delantera: Bool) -> Bool {
        sesion?.stopRunning()
        sesion = nil
        guard colaFotogramas.sync(execute: { activa }) else { return true }
        guard let camara = AVCaptureDevice.default(.builtInWideAngleCamera, for: .video, position: delantera ? .front : .back),
              let entrada = try? AVCaptureDeviceInput(device: camara) else { return false }
        let nueva = AVCaptureSession()
        // El sonido es del juego
        nueva.automaticallyConfiguresApplicationAudioSession = false
        nueva.sessionPreset = nueva.canSetSessionPreset(.hd1280x720) ? .hd1280x720 : .high
        let salida = AVCaptureVideoDataOutput()
        salida.videoSettings = [kCVPixelBufferPixelFormatTypeKey as String: kCVPixelFormatType_32BGRA]
        salida.alwaysDiscardsLateVideoFrames = true
        salida.setSampleBufferDelegate(self, queue: colaFotogramas)
        guard nueva.canAddInput(entrada), nueva.canAddOutput(salida) else { return false }
        nueva.addInput(entrada)
        nueva.addOutput(salida)
        nueva.startRunning()
        guard nueva.isRunning else { return false }
        sesion = nueva
        return true
    }

    /// Al volver ya no llega ningún fotograma más.
    func parar() {
        colaFotogramas.sync { activa = false }
        cola.async {
            self.sesion?.stopRunning()
            self.sesion = nil
        }
    }

    func captureOutput(_ output: AVCaptureOutput, didOutput sampleBuffer: CMSampleBuffer, from connection: AVCaptureConnection) {
        // La consola no pide más, y girarlos y reducirlos cuesta
        let ahora = CACurrentMediaTime()
        guard activa, ahora - ultimo >= 0.045, let imagen = CMSampleBufferGetImageBuffer(sampleBuffer) else { return }
        ultimo = ahora
        girar(connection)
        CVPixelBufferLockBaseAddress(imagen, .readOnly)
        defer { CVPixelBufferUnlockBaseAddress(imagen, .readOnly) }
        guard let base = CVPixelBufferGetBaseAddress(imagen) else { return }

        // El trozo del centro con la forma de las cámaras de la consola
        let paso = CVPixelBufferGetBytesPerRow(imagen)
        let anchoFoto = CVPixelBufferGetWidth(imagen)
        let altoFoto = CVPixelBufferGetHeight(imagen)
        let ancho = min(anchoFoto, altoFoto * Self.ancho / Self.alto)
        let alto = min(altoFoto, anchoFoto * Self.alto / Self.ancho)
        let inicio = base + (altoFoto - alto) / 2 * paso + (anchoFoto - ancho) / 2 * 4
        var trozo = vImage_Buffer(data: inicio, height: vImagePixelCount(alto), width: vImagePixelCount(ancho), rowBytes: paso)
        let bien: Bool = reducida.withUnsafeMutableBytes { (memoria: UnsafeMutableRawBufferPointer) -> Bool in
            var destino = vImage_Buffer(data: memoria.baseAddress, height: vImagePixelCount(Self.alto), width: vImagePixelCount(Self.ancho),
                                        rowBytes: Self.ancho * 4)
            guard vImageScale_ARGB8888(&trozo, &destino, nil, vImage_Flags(kvImageNoFlags)) == kvImageNoError else { return false }
            // De BGRA a RGBA
            let orden: [UInt8] = [2, 1, 0, 3]
            var mismo = destino
            return vImagePermuteChannels_ARGB8888(&mismo, &destino, orden, vImage_Flags(kvImageNoFlags)) == kvImageNoError
        }
        if bien { EmuCore.shared.ponerCamara(reducida, ancho: Self.ancho, alto: Self.alto, llenar: true) }
    }

    /// Como se esté sujetando el móvil. Se ve en el fotograma siguiente.
    private func girar(_ conexion: AVCaptureConnection) {
        DispatchQueue.main.async {
            let interfaz = UIApplication.shared.connectedScenes.compactMap { ($0 as? UIWindowScene)?.interfaceOrientation }.first ?? .portrait
            let nueva: AVCaptureVideoOrientation
            switch interfaz {
            case .landscapeLeft: nueva = .landscapeLeft
            case .landscapeRight: nueva = .landscapeRight
            default: nueva = .portrait
            }
            self.colaFotogramas.async { self.orientacion = nueva }
        }
        if conexion.isVideoOrientationSupported, conexion.videoOrientation != orientacion { conexion.videoOrientation = orientacion }
    }
}

/// «Cámara», en el menú de los juegos de 3DS (RetroCameraPanel en Android).
struct PanelCamara: View {
    @ObservedObject var camara: CamaraJuego
    let alJugar: () -> Void
    let alVolver: () -> Void
    @State private var elegidas: [PhotosPickerItem] = []

    var body: some View {
        PanelJuego(titulo: "Cámara", alto: 560, alVolver: alVolver) { colores in
            ScrollView {
                VStack(alignment: .leading, spacing: 12) {
                    pista("Elige qué ven las cámaras de la consola. Para leer un código QR, abre la cámara dentro del juego y elige aquí su imagen.", colores)
                    if let problema = camara.problema {
                        Text(problema)
                            .font(.system(size: 14, weight: .semibold, design: .rounded))
                            .foregroundStyle(Color(hex: 0xE0504C))
                            .fixedSize(horizontal: false, vertical: true)
                    }
                    galeria(colores)
                    pista("Si el diseño tiene varios códigos, elige todas sus imágenes a la vez. Si están en la misma, se separan solos. Toca aquí el siguiente cuando el juego lo pida.", colores)
                    opcion("Cámara trasera", "camera.fill", camara.fuente == .trasera, colores) { camara.usarMovil(.trasera) }
                    opcion("Cámara delantera", "person.crop.square", camara.fuente == .delantera, colores) { camara.usarMovil(.delantera) }
                    if camara.fuente != .nada { opcion("Desactivar la cámara", "xmark.circle.fill", false, colores) { camara.apagar() } }
                    BotonAmbar(texto: "Volver al juego", accion: alJugar)
                }
                .padding(.bottom, 4)
            }
        }
        .onChange(of: elegidas) { _, nuevas in
            guard !nuevas.isEmpty else { return }
            camara.abrir(nuevas)
            // Vacía, para poder elegir las mismas otra vez
            elegidas = []
        }
    }

    @ViewBuilder
    private func galeria(_ colores: ColoresUI) -> some View {
        let deGaleria: Bool = camara.imagenes.indices.contains { camara.fuente == .imagen($0) }
        PhotosPicker(selection: $elegidas, maxSelectionCount: 20, selectionBehavior: .ordered, matching: .images) {
            fila(camara.imagenes.isEmpty ? "Elegir imágenes de la galería" : "Elegir otras imágenes", "photo.fill", deGaleria, colores)
                .background(RoundedRectangle(cornerRadius: 18).fill(deGaleria ? Tinta.amber : colores.tarjeta))
                .background(RoundedRectangle(cornerRadius: 18).fill(deGaleria ? Color(hex: 0xB8741A) : colores.borde).offset(y: 5))
                .padding(.bottom, 5)
        }
        .buttonStyle(.plain)
        if !camara.imagenes.isEmpty {
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 8) {
                    ForEach(Array(camara.imagenes.enumerated()), id: \.element.id) { cual, imagen in miniatura(cual, imagen, colores) }
                }
                .padding(2)
            }
            if case .imagen(let cual) = camara.fuente {
                Text(numero(cual)).font(.system(size: 14, weight: .heavy, design: .rounded))
            }
        }
    }

    private func numero(_ cual: Int) -> String { String(format: T("Imagen %d de %d"), cual + 1, camara.imagenes.count) }

    private func miniatura(_ cual: Int, _ imagen: CamaraJuego.Imagen, _ colores: ColoresUI) -> some View {
        let puesta: Bool = camara.fuente == .imagen(cual)
        return Button {
            Vibracion.toque()
            camara.mostrar(cual)
        } label: {
            Image(uiImage: imagen.miniatura)
                .resizable()
                .scaledToFit()
                .padding(6)
                .frame(width: 76, height: 76)
                .background(RoundedRectangle(cornerRadius: 14).fill(Color.white))
                .overlay(RoundedRectangle(cornerRadius: 14).stroke(puesta ? Tinta.amber : colores.borde, lineWidth: puesta ? 4 : 1))
        }
        .buttonStyle(.plain)
        .accessibilityLabel(numero(cual))
        .accessibilityAddTraits(puesta ? .isSelected : [])
    }

    private func opcion(_ texto: String, _ icono: String, _ puesta: Bool, _ colores: ColoresUI, _ accion: @escaping () -> Void) -> some View {
        BotonArcilla(cara: puesta ? Tinta.amber : colores.tarjeta, canto: puesta ? Color(hex: 0xB8741A) : colores.borde, accion: accion) {
            fila(texto, icono, puesta, colores)
        }
    }

    private func fila(_ texto: String, _ icono: String, _ puesta: Bool, _ colores: ColoresUI) -> some View {
        HStack(spacing: 10) {
            Image(systemName: icono).frame(width: 24)
            Text(T(texto)).multilineTextAlignment(.leading)
            Spacer(minLength: 0)
        }
        .font(.system(size: 15, weight: .heavy, design: .rounded))
        .foregroundStyle(puesta ? Tinta.ink : colores.texto)
        .padding(.horizontal, 14)
        .padding(.vertical, 13)
    }

    private func pista(_ frase: String, _ colores: ColoresUI) -> some View {
        Text(T(frase))
            .font(.system(size: 14, weight: .semibold, design: .rounded))
            .foregroundStyle(colores.tenue)
            .fixedSize(horizontal: false, vertical: true)
    }
}
