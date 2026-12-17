import SwiftUI
import UIKit

extension UIColor {
    convenience init(hex: UInt32, alpha: CGFloat = 1) {
        let red = CGFloat((hex >> 16) & 0xFF) / 255
        let green = CGFloat((hex >> 8) & 0xFF) / 255
        let blue = CGFloat(hex & 0xFF) / 255
        self.init(red: red, green: green, blue: blue, alpha: alpha)
    }
}

extension Color {
    init(hex: UInt32) { self.init(UIColor(hex: hex)) }

    static func adaptive(light: UInt32, dark: UInt32) -> Color {
        Color(UIColor { traits in
            traits.userInterfaceStyle == .dark ? UIColor(hex: dark) : UIColor(hex: light)
        })
    }
}

/// Paleta i typografia Wieszaka — ten sam spokojny język co w wersji desktopowej.
enum Theme {
    static let canvas = Color.adaptive(light: 0xF3F3F0, dark: 0x141414)
    static let surface = Color.adaptive(light: 0xFFFFFF, dark: 0x1C1C1E)
    static let surface2 = Color.adaptive(light: 0xF6F6F3, dark: 0x242426)
    static let surface3 = Color.adaptive(light: 0xE9E9E5, dark: 0x2E2E30)
    static let ink = Color.adaptive(light: 0x1D1D1F, dark: 0xF5F5F7)
    static let ink2 = Color.adaptive(light: 0x5F5F64, dark: 0xA1A1A6)
    static let ink3 = Color.adaptive(light: 0x77777D, dark: 0x8E8E93)
    static let line = Color.adaptive(light: 0xE3E3DE, dark: 0x333336)
    static let accent = Color.adaptive(light: 0x0071E3, dark: 0x0A84FF)
    static let live = Color.adaptive(light: 0x2FB344, dark: 0x30D158)
    static let danger = Color.adaptive(light: 0xD70015, dark: 0xFF453A)
    static let heart = Color.adaptive(light: 0xFF375F, dark: 0xFF375F)
    static let vinted = Color.adaptive(light: 0x007782, dark: 0x4FD1C5)
    static let olx = Color.adaptive(light: 0x0B4F4A, dark: 0x7EE0D5)
    static let mediaBg = Color.adaptive(light: 0xE8E8E4, dark: 0x242426)
    static let warn = Color.adaptive(light: 0xB86E00, dark: 0xFF9F0A)
    static let primaryBg = Color.adaptive(light: 0x1D1D1F, dark: 0xF5F5F7)
    static let primaryInk = Color.adaptive(light: 0xFFFFFF, dark: 0x111111)
}

// MARK: - Buttons

struct PrimaryButtonStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(.system(size: 15, weight: .semibold))
            .foregroundStyle(Theme.primaryInk)
            .padding(.horizontal, 16)
            .padding(.vertical, 12)
            .background(Theme.primaryBg.opacity(configuration.isPressed ? 0.78 : 1), in: RoundedRectangle(cornerRadius: 12, style: .continuous))
    }
}

struct SecondaryButtonStyle: ButtonStyle {
    var tint: Color = Theme.ink
    var small: Bool = false
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(.system(size: small ? 12.5 : 14, weight: .semibold))
            .foregroundStyle(tint)
            .padding(.horizontal, small ? 10 : 14)
            .padding(.vertical, small ? 7 : 10)
            .background(Theme.surface.opacity(configuration.isPressed ? 0.65 : 1), in: RoundedRectangle(cornerRadius: small ? 9 : 11, style: .continuous))
            .overlay(RoundedRectangle(cornerRadius: small ? 9 : 11, style: .continuous).stroke(Theme.line, lineWidth: 1))
    }
}

// MARK: - Layout

/// Prosty układ zawijający (chipy, kraje, stany) — iOS 16+.
struct FlowLayout: Layout {
    var spacing: CGFloat = 6

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        let width = proposal.width ?? .infinity
        var x: CGFloat = 0
        var y: CGFloat = 0
        var rowHeight: CGFloat = 0
        for view in subviews {
            let size = view.sizeThatFits(.unspecified)
            if x > 0 && x + size.width > width {
                x = 0
                y += rowHeight + spacing
                rowHeight = 0
            }
            x += size.width + spacing
            rowHeight = max(rowHeight, size.height)
        }
        return CGSize(width: proposal.width ?? max(0, x - spacing), height: y + rowHeight)
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        var x = bounds.minX
        var y = bounds.minY
        var rowHeight: CGFloat = 0
        for view in subviews {
            let size = view.sizeThatFits(.unspecified)
            if x > bounds.minX && x + size.width > bounds.maxX {
                x = bounds.minX
                y += rowHeight + spacing
                rowHeight = 0
            }
            view.place(at: CGPoint(x: x, y: y), proposal: ProposedViewSize(size))
            x += size.width + spacing
            rowHeight = max(rowHeight, size.height)
        }
    }
}

extension View {
    func card(padding: CGFloat = 14, radius: CGFloat = 16) -> some View {
        self
            .padding(padding)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(Theme.surface, in: RoundedRectangle(cornerRadius: radius, style: .continuous))
            .overlay(RoundedRectangle(cornerRadius: radius, style: .continuous).stroke(Theme.line, lineWidth: 1))
    }
}

// MARK: - Basic components

struct SegmentOption: Identifiable {
    let id: String
    let label: String
}

struct PillSegmented: View {
    let options: [SegmentOption]
    let selected: String
    let onSelect: (String) -> Void

    var body: some View {
        HStack(spacing: 2) {
            ForEach(options) { option in
                Button {
                    onSelect(option.id)
                } label: {
                    Text(option.label)
                        .font(.system(size: 13, weight: .medium))
                        .foregroundStyle(selected == option.id ? Theme.ink : Theme.ink2)
                        .padding(.horizontal, 10)
                        .padding(.vertical, 7)
                        .frame(maxWidth: .infinity)
                        .background {
                            if selected == option.id {
                                RoundedRectangle(cornerRadius: 8, style: .continuous)
                                    .fill(Theme.surface)
                                    .shadow(color: .black.opacity(0.06), radius: 2, y: 1)
                            }
                        }
                }
                .buttonStyle(.plain)
            }
        }
        .padding(3)
        .background(Theme.surface2, in: RoundedRectangle(cornerRadius: 11, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: 11, style: .continuous).stroke(Theme.line, lineWidth: 1))
    }
}

struct ChipToggle: View {
    let title: String
    let active: Bool
    var action: () -> Void

    var body: some View {
        Button(action: action) {
            Text(title)
                .font(.system(size: 12.5, weight: .medium))
                .foregroundStyle(active ? Theme.accent : Theme.ink2)
                .padding(.horizontal, 11)
                .padding(.vertical, 7)
                .background(active ? Theme.accent.opacity(0.13) : Theme.surface, in: Capsule())
                .overlay(Capsule().stroke(active ? Theme.accent.opacity(0.5) : Theme.line, lineWidth: 1))
        }
        .buttonStyle(.plain)
    }
}

struct TagChip: View {
    let text: String
    var body: some View {
        Text(text)
            .font(.system(size: 11, weight: .medium))
            .foregroundStyle(Theme.ink2)
            .padding(.horizontal, 8)
            .padding(.vertical, 4)
            .background(Theme.surface2, in: RoundedRectangle(cornerRadius: 6, style: .continuous))
            .lineLimit(1)
    }
}

struct LampDot: View {
    let color: Color
    var size: CGFloat = 8
    var body: some View {
        Circle().fill(color).frame(width: size, height: size)
    }
}

struct PlatformDot: View {
    let platform: String
    var body: some View {
        Circle()
            .fill(platform == "olx" ? Theme.olx : Theme.vinted)
            .frame(width: 7, height: 7)
    }
}

struct PlatformBadge: View {
    let platform: String
    var body: some View {
        HStack(spacing: 4) {
            PlatformDot(platform: platform)
            Text(platform == "olx" ? "OLX" : "Vinted")
                .font(.system(size: 10.5, weight: .semibold))
                .foregroundStyle(Theme.ink)
        }
        .padding(.horizontal, 7)
        .padding(.vertical, 4)
        .background(.regularMaterial, in: Capsule())
    }
}

struct PlatformTag: View {
    let platform: String
    var body: some View {
        Text(platform == "olx" ? "OLX" : "VINTED")
            .font(.system(size: 9.5, weight: .bold))
            .tracking(0.4)
            .foregroundStyle(platform == "olx" ? Theme.olx : Theme.vinted)
            .padding(.horizontal, 6)
            .padding(.vertical, 2.5)
            .background(Theme.surface2, in: RoundedRectangle(cornerRadius: 5, style: .continuous))
    }
}

struct SearchField: View {
    let placeholder: String
    @Binding var text: String

    var body: some View {
        HStack(spacing: 8) {
            Image(systemName: "magnifyingglass")
                .font(.system(size: 14, weight: .medium))
                .foregroundStyle(Theme.ink3)
            TextField(placeholder, text: $text)
                .font(.system(size: 15))
                .foregroundStyle(Theme.ink)
                .autocorrectionDisabled()
                .textInputAutocapitalization(.never)
            if !text.isEmpty {
                Button {
                    text = ""
                } label: {
                    Image(systemName: "xmark.circle.fill")
                        .font(.system(size: 15))
                        .foregroundStyle(Theme.ink3)
                }
                .buttonStyle(.plain)
            }
        }
        .padding(.horizontal, 12)
        .frame(height: 42)
        .background(Theme.surface, in: RoundedRectangle(cornerRadius: 12, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: 12, style: .continuous).stroke(Theme.line, lineWidth: 1))
    }
}

struct EmptyStateView: View {
    let icon: String
    let title: String
    let message: String
    var buttonTitle: String? = nil
    var action: (() -> Void)? = nil

    var body: some View {
        VStack(spacing: 10) {
            Image(systemName: icon)
                .font(.system(size: 28, weight: .regular))
                .foregroundStyle(Theme.ink3)
                .frame(width: 64, height: 64)
                .background(Theme.surface2, in: Circle())
            Text(title)
                .font(.system(size: 17, weight: .semibold))
                .foregroundStyle(Theme.ink)
                .multilineTextAlignment(.center)
            Text(message)
                .font(.system(size: 13.5))
                .foregroundStyle(Theme.ink2)
                .multilineTextAlignment(.center)
                .fixedSize(horizontal: false, vertical: true)
            if let buttonTitle = buttonTitle, let action = action {
                Button(buttonTitle, action: action)
                    .buttonStyle(PrimaryButtonStyle())
                    .padding(.top, 4)
            }
        }
        .frame(maxWidth: .infinity)
        .padding(.vertical, 30)
        .padding(.horizontal, 18)
    }
}

struct ToastView: View {
    let toast: ToastMessage

    var body: some View {
        HStack(alignment: .top, spacing: 9) {
            Image(systemName: toast.kind == "error" ? "exclamationmark.triangle.fill" : "checkmark.circle.fill")
                .foregroundStyle(toast.kind == "error" ? Color.orange : Theme.live)
                .font(.system(size: 16, weight: .semibold))
            VStack(alignment: .leading, spacing: 1) {
                Text(toast.title)
                    .font(.system(size: 13.5, weight: .semibold))
                    .foregroundStyle(.white)
                if !toast.subtitle.isEmpty {
                    Text(toast.subtitle)
                        .font(.system(size: 12))
                        .foregroundStyle(.white.opacity(0.74))
                        .lineLimit(2)
                }
            }
            Spacer(minLength: 0)
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 11)
        .background(Color(hex: 0x1D1D1F).opacity(0.97), in: RoundedRectangle(cornerRadius: 14, style: .continuous))
        .shadow(color: .black.opacity(0.22), radius: 12, y: 5)
    }
}

struct InfoRow: View {
    let label: String
    let value: String
    var body: some View {
        HStack(alignment: .top) {
            Text(label).font(.system(size: 13)).foregroundStyle(Theme.ink2)
            Spacer(minLength: 12)
            Text(value).font(.system(size: 13, weight: .medium)).foregroundStyle(Theme.ink).multilineTextAlignment(.trailing)
        }
    }
}

struct FormField: View {
    let label: String
    let placeholder: String
    @Binding var text: String
    var keyboard: UIKeyboardType = .default
    var mono: Bool = false

    var body: some View {
        VStack(alignment: .leading, spacing: 5) {
            Text(label)
                .font(.system(size: 11.5, weight: .semibold))
                .foregroundStyle(Theme.ink2)
            TextField(placeholder, text: $text)
                .font(.system(size: 15, design: mono ? .monospaced : .default))
                .foregroundStyle(Theme.ink)
                .keyboardType(keyboard)
                .autocorrectionDisabled()
                .textInputAutocapitalization(.never)
                .padding(.horizontal, 11)
                .frame(height: 40)
                .background(Theme.surface2, in: RoundedRectangle(cornerRadius: 10, style: .continuous))
                .overlay(RoundedRectangle(cornerRadius: 10, style: .continuous).stroke(Theme.line, lineWidth: 1))
        }
    }
}
