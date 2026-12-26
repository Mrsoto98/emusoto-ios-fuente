import SwiftUI

/// Pestaña «Mandos»: los que hay conectados, probarlos y cómo conectar uno (GamepadsPage en Android).
struct PaginaMandos: View {
    let estilo: EstiloArte
    let colores: ColoresUI
    @AppStorage(Preferencias.mandoNintendo) private var nintendo = false
    @ObservedObject private var mando = MandoFisico.shared
    @State private var asignando = false

    private static let pasos = [
        "Pon el mando en modo emparejar. En PlayStation, mantén SHARE y PS. En Xbox, mantén el botón que hay junto al cable. En otros, busca un botón pequeño o mantén HOME.",
        "En el iPhone, abre Ajustes → Bluetooth y elige el mando en la lista.",
        "Con cable, solo tienes que enchufarlo. Puede que necesites un adaptador.",
        "Mientras juegas, SELECT y START a la vez abren el menú. SELECT y R cambian la velocidad.",
    ]

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 14) {
                Text(T("Mandos")).font(.system(size: 28, weight: .heavy, design: .rounded))
                Text(T("Conecta un mando por Bluetooth o por cable y juega. No hay que configurar nada."))
                    .font(.system(size: 15, weight: .semibold, design: .rounded))
                    .foregroundStyle(colores.tenue)
                conectados
                TarjetaAjuste("Mi mando es tipo Nintendo", "Actívalo si A y B, o X e Y, te salen al revés.", colores: colores) {
                    Toggle(T("Cambiar los botones"), isOn: $nintendo)
                }
                BotonAjuste("Elegir los botones para DS", "gamecontroller.fill") { asignando = true }
                Text(T("Cómo conectarlo"))
                    .font(.system(size: 19, weight: .heavy, design: .rounded))
                    .padding(.top, 6)
                VStack(alignment: .leading, spacing: 12) {
                    ForEach(Self.pasos.indices, id: \.self) { i in
                        HStack(alignment: .top, spacing: 12) {
                            NumeroPaso(numero: i + 1)
                            Text(T(Self.pasos[i]))
                                .font(.system(size: 15, weight: .semibold, design: .rounded))
                                .fixedSize(horizontal: false, vertical: true)
                                .padding(.top, 4)
                        }
                    }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(16)
                .background(RoundedRectangle(cornerRadius: 20).fill(colores.tarjeta))
                .background(RoundedRectangle(cornerRadius: 20).fill(colores.borde).offset(y: 4))
                .padding(.bottom, 4)
            }
            .foregroundStyle(colores.texto)
            .tint(Tinta.amber)
            .padding(18)
        }
        .sheet(isPresented: $asignando) { PaginaBotonesMando() }
    }

    private var conectados: some View {
        VStack(alignment: .leading, spacing: 10) {
            if mando.nombres.isEmpty {
                HStack(spacing: 14) {
                    Mascota(postura: .doubt).frame(width: 76, height: 76)
                    Text(T("Todavía no hay ningún mando conectado."))
                        .font(.system(size: 15, weight: .bold, design: .rounded))
                }
            } else {
                ForEach(mando.nombres.indices, id: \.self) { i in
                    HStack(spacing: 12) {
                        NumeroPaso(numero: i + 1)
                        Text(mando.nombres[i]).font(.system(size: 16, weight: .heavy, design: .rounded)).lineLimit(2)
                    }
                }
                Text(mando.ultimo.map { String(format: T("Has pulsado: %@"), $0) } ?? T("Conectado. Pulsa un botón para probarlo."))
                    .font(.system(size: 14, weight: .bold, design: .rounded))
                    .foregroundStyle(colores.tenue)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(16)
        .background(RoundedRectangle(cornerRadius: 20).fill(colores.tarjeta))
        .background(RoundedRectangle(cornerRadius: 20).fill(colores.borde).offset(y: 4))
        .padding(.bottom, 4)
    }
}

/// Pestaña «Ayuda»: preguntas que se abren al tocarlas (HelpPage en Android).
struct PaginaAyuda: View {
    let colores: ColoresUI
    @State private var abierta: Int?
    @AppStorage(Preferencias.paseoVisto) private var paseoVisto = true

    private static let preguntas: [(String, String)] = [
        ("¿Qué juegos puedo abrir?",
         "DS: .nds. Game Boy: .gb, .gbc y .gba. 3DS: .3ds, .cci, .cxi y .3dsx. PSP: .iso, .cso, .chd y .pbp. También pueden ir dentro de un .zip o un .7z.\n\nUsa copias de tus propios juegos. La app no trae ni descarga ninguno."),
        ("Un juego de 3DS no se abre",
         "Lo más seguro es que esté cifrado. La copia de tu consola hay que guardarla descifrada. Los archivos .cia tampoco sirven, porque son instaladores."),
        ("El juego va lento",
         "Abre el menú de pausa, toca Calidad, ponla en ×1 y activa el modo rápido. La 3DS y la PSP piden un iPhone potente, y aun así algunos juegos irán lentos. También ayuda cerrar otras apps y dejar que el móvil se enfríe."),
        ("¿Cómo consigo más calidad de imagen?",
         "Mantén pulsado un juego o, mientras juegas, toca Calidad en el menú de pausa. La DS, la 3DS y la PSP se dibujan hasta con cuatro veces más resolución, y en la DS y la 3DS también puedes mejorar los dibujos. Los juegos de GBA y Game Boy tienen filtros que suavizan la imagen."),
        ("¿A qué puedo jugar online?",
         "A los juegos de DS con Nintendo WFC, con servidores de fans. Game Boy, GBA, 3DS y PSP no tienen online en esta app."),
        ("¿Se guarda mi partida?",
         "Guardar dentro del juego funciona siempre. Desde el menú también puedes guardar cualquier momento, y al salir se guarda uno solo en la ranura «Rápida»."),
        ("¿Cómo muevo los botones?",
         "En la pestaña Aspecto, toca una consola, ve a Botones y pulsa «Mover botones y pantallas». También puedes hacerlo desde el menú mientras juegas."),
    ]

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 12) {
                Text(T("Ayuda")).font(.system(size: 28, weight: .heavy, design: .rounded)).padding(.bottom, 4)
                BotonArcilla(cara: Tinta.amber, canto: Color(hex: 0xB8741A)) {
                    withAnimation { paseoVisto = false }
                } contenido: {
                    HStack(spacing: 12) {
                        Mascota(postura: .wave).frame(height: 56)
                        Text(T("Ver el paseo por la app"))
                            .font(.system(size: 17, weight: .heavy, design: .rounded))
                            .foregroundStyle(Tinta.ink)
                        Spacer(minLength: 0)
                    }
                    .padding(.horizontal, 14)
                    .padding(.vertical, 8)
                }
                .padding(.bottom, 2)
                ForEach(Self.preguntas.indices, id: \.self) { i in
                    let activa = abierta == i
                    Button {
                        Vibracion.toque()
                        withAnimation(.easeOut(duration: 0.2)) { abierta = activa ? nil : i }
                    } label: {
                        VStack(alignment: .leading, spacing: 8) {
                            HStack {
                                Text(T(Self.preguntas[i].0)).font(.system(size: 16, weight: .heavy, design: .rounded))
                                Spacer(minLength: 8)
                                Image(systemName: activa ? "chevron.up" : "chevron.down")
                                    .font(.system(size: 14, weight: .heavy))
                                    .foregroundStyle(colores.tenue)
                            }
                            if activa {
                                Text(T(Self.preguntas[i].1))
                                    .font(.system(size: 15, weight: .semibold, design: .rounded))
                                    .fixedSize(horizontal: false, vertical: true)
                            }
                        }
                        .multilineTextAlignment(.leading)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .padding(16)
                        .background(RoundedRectangle(cornerRadius: 18).fill(colores.tarjeta))
                        .background(RoundedRectangle(cornerRadius: 18).fill(colores.borde).offset(y: 4))
                        .padding(.bottom, 4)
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                }
            }
            .foregroundStyle(colores.texto)
            .padding(18)
        }
    }
}
