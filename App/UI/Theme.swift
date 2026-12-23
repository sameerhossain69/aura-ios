import AuraCore
import SwiftUI

extension Color { init(_ hex: UInt32) { self.init(.sRGB, red: Double(hex >> 16 & 255) / 255, green: Double(hex >> 8 & 255) / 255, blue: Double(hex & 255) / 255) } }

/// Day ring and Classic, with the same colours and type as on Android.
struct Theme: Equatable {
    var ring: Bool, ground: Color, raised: Color, higher: Color, line: Color, text: Color, muted: Color, danger: Color, light: Color, deep: Color

    static let sun = Color(0xFFD84D), sky = Color(0x7CC7FF), coral = Color(0xFF8A6B), past = Color(0x4C5796), tick = Color(0x3A4378)

    static func make(ring: Bool, hour: Int) -> Theme {
        if ring { return Theme(ring: true, ground: Color(0x0F1533), raised: Color(0x182045), higher: Color(0x26305F), line: Color(0x2E386B), text: Color(0xF4F5FF), muted: Color(0xB3B9DE), danger: Color(0xFF9A7E), light: sun, deep: sky) }
        // Classic light follows the day: warm at dawn, clear at noon, amber in the evening, cool at night.
        let (l, d): (UInt32, UInt32) = (5...10).contains(hour) ? (0xFFD9A0, 0xEE9A6B) : (11...15).contains(hour) ? (0xD3EBC9, 0x7FBFA6) : (16...19).contains(hour) ? (0xFFC98A, 0xE8835A) : (0xC3D3F2, 0x7F97CE)
        return Theme(ring: false, ground: Color(0x101214), raised: Color(0x191C1F), higher: Color(0x23272B), line: Color(0x2E3338), text: Color(0xF1EEE8), muted: Color(0xA5A9AD), danger: Color(0xF08A7B), light: Color(l), deep: Color(d))
    }
    var brush: AnyShapeStyle { ring ? AnyShapeStyle(light) : AnyShapeStyle(LinearGradient(colors: [light, deep], startPoint: .topLeading, endPoint: .bottomTrailing)) }
    func round(_ size: CGFloat) -> CGFloat { ring ? size * 0.32 : size / 2 }

    enum Role { case huge, display, title, section, item, body, small, tiny }
    func font(_ r: Role) -> Font {
        if ring {
            switch r {
            case .huge: return .custom("Sora-SemiBold", size: 36, relativeTo: .largeTitle)
            case .display: return .custom("Sora-SemiBold", size: 24, relativeTo: .title)
            case .title: return .custom("Sora-SemiBold", size: 18, relativeTo: .title3)
            case .section: return .custom("Sora-SemiBold", size: 15, relativeTo: .headline)
            case .item: return .custom("Sora-Regular", size: 15, relativeTo: .body)
            case .body: return .custom("Sora-Regular", size: 13, relativeTo: .callout)
            case .small: return .custom("Sora-Regular", size: 12, relativeTo: .footnote)
            case .tiny: return .custom("Sora-SemiBold", size: 11, relativeTo: .caption)
            }
        }
        switch r {
        case .huge: return .custom("Newsreader-Regular", size: 48, relativeTo: .largeTitle)
        case .display: return .custom("Newsreader-Regular", size: 32, relativeTo: .title)
        case .title: return .custom("Figtree-SemiBold", size: 20, relativeTo: .title3)
        case .section: return .custom("Figtree-SemiBold", size: 16, relativeTo: .headline)
        case .item: return .custom("Figtree-Regular", size: 16, relativeTo: .body)
        case .body: return .custom("Figtree-Regular", size: 14, relativeTo: .callout)
        case .small: return .custom("Figtree-Regular", size: 13, relativeTo: .footnote)
        case .tiny: return .custom("Figtree-Medium", size: 12, relativeTo: .caption)
        }
    }
}

private struct ThemeKey: EnvironmentKey { static let defaultValue = Theme.make(ring: true, hour: 8) }
extension EnvironmentValues { var theme: Theme { get { self[ThemeKey.self] } set { self[ThemeKey.self] = newValue } } }

extension Priority { var color: Color { [Color(0x7D868E), Color(0x9DB7C9), Color(0xF0C274), Color(0xF08A7B)][rawValue] } }

extension View {
    func font(_ t: Theme, _ r: Theme.Role) -> some View { font(t.font(r)) }
    func panel(_ t: Theme) -> some View { frame(maxWidth: .infinity, alignment: .leading).padding(18).background(t.raised, in: .rect(cornerRadius: 20)) }
}
