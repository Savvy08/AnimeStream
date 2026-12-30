import AppKit
import SwiftUI

// современная чистая палитра без блюра (win11 fluent + macos 27, темная и светлая)
enum AppPalette {
    static let canvas = adaptive(
        light: NSColor(red: 0.961, green: 0.965, blue: 0.980, alpha: 1.0), // #F5F6FA
        dark: NSColor(red: 0.067, green: 0.075, blue: 0.098, alpha: 1.0)   // #111319
    )

    static let sidebar = adaptive(
        light: NSColor(red: 0.929, green: 0.937, blue: 0.957, alpha: 1.0), // #EDEFF4
        dark: NSColor(red: 0.086, green: 0.098, blue: 0.125, alpha: 1.0)   // #161920
    )

    static let surface = adaptive(
        light: NSColor(red: 1.000, green: 1.000, blue: 1.000, alpha: 1.0), // #FFFFFF
        dark: NSColor(red: 0.114, green: 0.129, blue: 0.165, alpha: 1.0)   // #1D212A
    )

    static let surfaceElevated = adaptive(
        light: NSColor(red: 0.976, green: 0.980, blue: 0.992, alpha: 1.0), // #F9FAFD
        dark: NSColor(red: 0.145, green: 0.165, blue: 0.212, alpha: 1.0)   // #252A36
    )

    static let input = adaptive(
        light: NSColor(red: 1.000, green: 1.000, blue: 1.000, alpha: 1.0),
        dark: NSColor(red: 0.098, green: 0.110, blue: 0.141, alpha: 1.0)   // #191C24
    )

    static let border = adaptive(
        light: NSColor(white: 0.0, alpha: 0.08),
        dark: NSColor(white: 1.0, alpha: 0.08)
    )

    static let borderHover = adaptive(
        light: NSColor(white: 0.0, alpha: 0.18),
        dark: NSColor(white: 1.0, alpha: 0.18)
    )

    static let yummyAccent = Color(red: 0.91, green: 0.30, blue: 0.44)
    static let completedCheck = Color(red: 0.16, green: 0.78, blue: 0.42)
    static var animationsEnabled: Bool = true

    // цвета статусов: смотрю - зеленый, планы - оранжевый, отложено - фиолетовый, просмотрено - серый
    static func statusColor(_ status: WatchStatus) -> Color {
        switch status {
        case .watching: return Color(red: 0.16, green: 0.72, blue: 0.38)
        case .planned: return Color(red: 0.92, green: 0.54, blue: 0.14)
        case .onHold: return Color(red: 0.60, green: 0.36, blue: 0.90)
        case .completed: return Color(red: 0.48, green: 0.51, blue: 0.56)
        }
    }

    private static func adaptive(light: NSColor, dark: NSColor) -> Color {
        Color(nsColor: NSColor(name: nil) { appearance in
            let match = appearance.bestMatch(from: [.darkAqua, .aqua])
            return match == .darkAqua ? dark : light
        })
    }
}

// единый стиль кнопок в нашей палитре (без старых серых системных кнопок)
enum AppButtonVariant {
    case primary
    case secondary
    case destructive
}

struct AppButtonStyle: ButtonStyle {
    var variant: AppButtonVariant = .secondary
    var compact: Bool = false

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(.system(size: compact ? 12 : 13, weight: .medium))
            .lineLimit(1)
            .fixedSize(horizontal: true, vertical: false)
            .padding(.horizontal, compact ? 10 : 13)
            .padding(.vertical, compact ? 5 : 7)
            .background(backgroundColor(pressed: configuration.isPressed))
            .foregroundStyle(foregroundColor)
            .cornerRadius(8)
            .overlay(
                RoundedRectangle(cornerRadius: 8)
                    .stroke(borderColor, lineWidth: 1)
            )
            .scaleEffect(configuration.isPressed && AppPalette.animationsEnabled ? 0.96 : 1.0)
            .opacity(configuration.isPressed ? 0.88 : 1.0)
            .animation(AppPalette.animationsEnabled ? .easeOut(duration: 0.12) : nil, value: configuration.isPressed)
    }

    private func backgroundColor(pressed: Bool) -> Color {
        switch variant {
        case .primary:
            return Color.accentColor.opacity(pressed ? 0.82 : 0.96)
        case .secondary:
            return pressed ? AppPalette.surface : AppPalette.surfaceElevated
        case .destructive:
            return Color.red.opacity(pressed ? 0.22 : 0.14)
        }
    }

    private var foregroundColor: Color {
        switch variant {
        case .primary: return .white
        case .secondary: return .primary
        case .destructive: return .red
        }
    }

    private var borderColor: Color {
        switch variant {
        case .primary: return Color.white.opacity(0.12)
        case .secondary: return AppPalette.border
        case .destructive: return Color.red.opacity(0.32)
        }
    }
}

// современный сегмент-переключатель без старого серого системного стиля
struct AppSegmentedControl<T: Hashable & Identifiable>: View {
    let options: [T]
    @Binding var selection: T
    let title: (T) -> String
    var systemImage: ((T) -> String)? = nil

    var body: some View {
        HStack(spacing: 3) {
            ForEach(options) { item in
                let active = (selection == item)
                Button {
                    selection = item
                } label: {
                    HStack(spacing: 5) {
                        if let icon = systemImage?(item) {
                            Image(systemName: icon)
                                .font(.system(size: 11, weight: .medium))
                        }
                        Text(title(item))
                            .font(.system(size: 12, weight: active ? .semibold : .medium))
                            .lineLimit(1)
                            .fixedSize(horizontal: true, vertical: false)
                    }
                    .padding(.horizontal, 12)
                    .padding(.vertical, 6)
                    .frame(maxWidth: .infinity)
                    .background(active ? Color.accentColor.opacity(0.18) : Color.clear)
                    .foregroundStyle(active ? Color.accentColor : .secondary)
                    .cornerRadius(7)
                    .overlay(
                        RoundedRectangle(cornerRadius: 7)
                            .stroke(active ? Color.accentColor.opacity(0.42) : Color.clear, lineWidth: 1)
                    )
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
            }
        }
        .padding(3)
        .background(AppPalette.input)
        .cornerRadius(9)
        .overlay(RoundedRectangle(cornerRadius: 9).stroke(AppPalette.border, lineWidth: 1))
        .animation(AppPalette.animationsEnabled ? .easeInOut(duration: 0.16) : nil, value: selection)
    }
}

// сегмент-переключатель с возможностью снятия выделения (для ручного режима)
struct AppOptionalSegmentedControl<T: Hashable & Identifiable>: View {
    let options: [T]
    let selection: T?
    let title: (T) -> String
    let onSelect: (T) -> Void

    var body: some View {
        HStack(spacing: 3) {
            ForEach(options) { item in
                let active = (selection == item)
                Button {
                    onSelect(item)
                } label: {
                    Text(title(item))
                        .font(.system(size: 12, weight: active ? .semibold : .medium))
                        .lineLimit(1)
                        .fixedSize(horizontal: true, vertical: false)
                        .padding(.horizontal, 12)
                        .padding(.vertical, 6)
                        .frame(maxWidth: .infinity)
                        .background(active ? Color.accentColor.opacity(0.18) : Color.clear)
                        .foregroundStyle(active ? Color.accentColor : .secondary)
                        .cornerRadius(7)
                        .overlay(
                            RoundedRectangle(cornerRadius: 7)
                                .stroke(active ? Color.accentColor.opacity(0.42) : Color.clear, lineWidth: 1)
                        )
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
            }
        }
        .padding(3)
        .background(AppPalette.input)
        .cornerRadius(9)
        .overlay(RoundedRectangle(cornerRadius: 9).stroke(AppPalette.border, lineWidth: 1))
        .animation(AppPalette.animationsEnabled ? .easeInOut(duration: 0.16) : nil, value: selection)
    }
}

// современный кастомный ползунок в единой палитре (без системной расчески рисок)
struct AppSlider: View {
    @Binding var value: Double
    let range: ClosedRange<Double>
    let step: Double
    var tint: Color = .accentColor
    var onCommit: ((Double) -> Void)? = nil

    @State private var isDragging: Bool = false
    @State private var isHovering: Bool = false

    private var progress: Double {
        let span = range.upperBound - range.lowerBound
        guard span > 0 else { return 0 }
        return min(1, max(0, (value - range.lowerBound) / span))
    }

    var body: some View {
        GeometryReader { geo in
            let width = max(1, geo.size.width)
            let thumbSize: CGFloat = isDragging ? 17 : (isHovering ? 16 : 15)
            let usable = max(1, width - thumbSize)
            let thumbX = usable * progress

            ZStack(alignment: .leading) {
                Capsule()
                    .fill(AppPalette.input)
                    .frame(height: 6)
                    .overlay(
                        Capsule()
                            .stroke(AppPalette.border, lineWidth: 1)
                    )

                Capsule()
                    .fill(tint)
                    .frame(width: max(6, thumbX + thumbSize / 2), height: 6)

                Circle()
                    .fill(Color.white)
                    .frame(width: thumbSize, height: thumbSize)
                    .overlay(
                        Circle()
                            .stroke(tint.opacity(0.9), lineWidth: 2)
                    )
                    .shadow(color: Color.black.opacity(0.28), radius: isDragging ? 4 : 2, y: 1)
                    .offset(x: thumbX)
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .contentShape(Rectangle())
            .onHover { hovering in
                isHovering = hovering
            }
            .gesture(
                DragGesture(minimumDistance: 0)
                    .onChanged { gesture in
                        isDragging = true
                        let ratio = min(1, max(0, (gesture.location.x - thumbSize / 2) / usable))
                        let raw = range.lowerBound + ratio * (range.upperBound - range.lowerBound)
                        value = snapped(raw)
                    }
                    .onEnded { gesture in
                        let ratio = min(1, max(0, (gesture.location.x - thumbSize / 2) / usable))
                        let raw = range.lowerBound + ratio * (range.upperBound - range.lowerBound)
                        let finalValue = snapped(raw)
                        value = finalValue
                        isDragging = false
                        onCommit?(finalValue)
                    }
            )
        }
        .frame(height: 22)
    }

    private func snapped(_ raw: Double) -> Double {
        guard step > 0 else { return min(range.upperBound, max(range.lowerBound, raw)) }
        let steps = ((raw - range.lowerBound) / step).rounded()
        let v = range.lowerBound + steps * step
        return min(range.upperBound, max(range.lowerBound, v))
    }
}

// единое поле ввода в нашей палитре
struct AppTextFieldStyle: TextFieldStyle {
    func _body(configuration: TextField<Self._Label>) -> some View {
        configuration
            .textFieldStyle(.plain)
            .font(.subheadline)
            .padding(.horizontal, 10)
            .padding(.vertical, 7)
            .background(AppPalette.input)
            .cornerRadius(8)
            .overlay(RoundedRectangle(cornerRadius: 8).stroke(AppPalette.border, lineWidth: 1))
    }
}

// современный чекбокс в нашей палитре (вместо старого системного)
struct AppCheckboxToggleStyle: ToggleStyle {
    func makeBody(configuration: Configuration) -> some View {
        Button {
            withAnimation(AppPalette.animationsEnabled ? .easeOut(duration: 0.14) : nil) {
                configuration.isOn.toggle()
            }
        } label: {
            HStack(spacing: 8) {
                ZStack {
                    RoundedRectangle(cornerRadius: 5)
                        .fill(configuration.isOn ? Color.accentColor : AppPalette.input)
                        .frame(width: 17, height: 17)
                        .overlay(
                            RoundedRectangle(cornerRadius: 5)
                                .stroke(configuration.isOn ? Color.accentColor : AppPalette.borderHover, lineWidth: 1)
                        )
                    if configuration.isOn {
                        Image(systemName: "checkmark")
                            .font(.system(size: 10, weight: .bold))
                            .foregroundStyle(.white)
                    }
                }
                configuration.label
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }
}
