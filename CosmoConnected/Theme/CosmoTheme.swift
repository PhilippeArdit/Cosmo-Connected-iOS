import SwiftUI
import UIKit

enum CosmoTheme {
    /// Brand ink — slightly lighter in dark mode for contrast on dark surfaces.
    static let ink = Color(light: UIColor(red: 0.129, green: 0.235, blue: 0.278, alpha: 1),
                           dark: UIColor(red: 0.72, green: 0.84, blue: 0.88, alpha: 1))

    static let accent = Color(red: 1.0, green: 0.753, blue: 0.263) // #FFC043

    static let tripLine = Color(light: UIColor(red: 0.05, green: 0.55, blue: 0.58, alpha: 1),
                                dark: UIColor(red: 0.35, green: 0.78, blue: 0.82, alpha: 1))

    static let background = Color(light: UIColor(red: 0.965, green: 0.969, blue: 0.973, alpha: 1),
                                  dark: UIColor(red: 0.07, green: 0.09, blue: 0.11, alpha: 1))

    static let card = Color(light: .white,
                            dark: UIColor(red: 0.14, green: 0.16, blue: 0.18, alpha: 1))

    static let controlIdle = Color(light: UIColor(red: 0.93, green: 0.94, blue: 0.95, alpha: 1),
                                   dark: UIColor(red: 0.22, green: 0.24, blue: 0.27, alpha: 1))

    static let controlActive = Color(light: UIColor(red: 0.129, green: 0.235, blue: 0.278, alpha: 1),
                                     dark: UIColor(red: 0.30, green: 0.55, blue: 0.62, alpha: 1))

    static let primaryText = Color(light: UIColor(red: 0.129, green: 0.235, blue: 0.278, alpha: 1),
                                   dark: UIColor(white: 0.95, alpha: 1))

    static let danger = Color(red: 0.86, green: 0.24, blue: 0.22)
    static let success = Color(light: UIColor(red: 0.20, green: 0.62, blue: 0.45, alpha: 1),
                               dark: UIColor(red: 0.35, green: 0.78, blue: 0.58, alpha: 1))

    static let cardShadow = Color(light: UIColor.black.withAlphaComponent(0.06),
                                  dark: UIColor.black.withAlphaComponent(0.35))
}

extension Color {
    init(light: UIColor, dark: UIColor) {
        self.init(uiColor: UIColor { traits in
            traits.userInterfaceStyle == .dark ? dark : light
        })
    }
}

extension View {
    func cosmoCard() -> some View {
        self
            .padding(16)
            .background(CosmoTheme.card)
            .clipShape(RoundedRectangle(cornerRadius: 16, style: .continuous))
            .shadow(color: CosmoTheme.cardShadow, radius: 10, y: 4)
    }
}
