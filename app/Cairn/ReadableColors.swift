import SwiftUI

/// The system's grey, blue and red are under 4.5:1 on a light list background, which
/// is too faint for small text. These are darker in light mode and leave dark
/// mode and Increase Contrast to the system.
extension Color {
    static let readableSecondary = Color(uiColor: UIColor { traits in
        traits.keepsSystemColors ? .secondaryLabel : UIColor(red: 0.38, green: 0.38, blue: 0.40, alpha: 1)
    })

    static let readableTint = Color(uiColor: UIColor { traits in
        traits.keepsSystemColors ? .systemBlue : UIColor(red: 0, green: 0.37, blue: 0.76, alpha: 1)
    })

    static let readableError = Color(uiColor: UIColor { traits in
        traits.keepsSystemColors ? .systemRed : UIColor(red: 0.76, green: 0.07, blue: 0.10, alpha: 1)
    })
}

extension Section where Parent == Text, Content: View, Footer == EmptyView {
    /// A titled section whose title is dark enough to read.
    init(readable title: LocalizedStringKey, @ViewBuilder content: () -> Content) {
        self.init(content: content) {
            Text(title).foregroundStyle(Color.readableSecondary)
        }
    }
}

private extension UITraitCollection {
    var keepsSystemColors: Bool {
        userInterfaceStyle == .dark || accessibilityContrast == .high
    }
}
