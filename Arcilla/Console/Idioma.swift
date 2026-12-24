import Foundation

/// Traduce un texto de la app (las claves son el texto en español; ver Resources/<idioma>.lproj).
func T(_ texto: String) -> String {
    Bundle.main.localizedString(forKey: texto, value: texto, table: nil)
}
