import Combine
import SwiftUI

enum ControlRoomTheme {
    static let canvas = Color(red: 0.045, green: 0.052, blue: 0.058)
    static let sidebar = Color(red: 0.065, green: 0.074, blue: 0.080)
    static let panel = Color.white.opacity(0.055)
    static let panelStrong = Color.white.opacity(0.085)
    static let line = Color.white.opacity(0.09)
    static let text = Color(red: 0.91, green: 0.93, blue: 0.92)
    static let secondary = Color(red: 0.57, green: 0.62, blue: 0.62)
    static let mint = Color(red: 0.35, green: 0.91, blue: 0.68)
    static let cyan = Color(red: 0.35, green: 0.77, blue: 0.92)
    static let amber = Color(red: 0.96, green: 0.68, blue: 0.28)
    static let red = Color(red: 0.96, green: 0.36, blue: 0.36)
    static let buttonPrimary = mint
    static let buttonSecondary = Color.white.opacity(0.14)
}

struct ControlRoomBackground: View {
    var body: some View {
        ZStack {
            ControlRoomTheme.canvas
            LinearGradient(
                colors: [
                    ControlRoomTheme.cyan.opacity(0.06),
                    .clear,
                    ControlRoomTheme.mint.opacity(0.035)
                ],
                startPoint: .topLeading,
                endPoint: .bottomTrailing
            )
            Canvas { context, size in
                var path = Path()
                let gap: CGFloat = 34
                stride(from: CGFloat(0), through: size.width, by: gap).forEach { x in
                    path.move(to: CGPoint(x: x, y: 0))
                    path.addLine(to: CGPoint(x: x, y: size.height))
                }
                stride(from: CGFloat(0), through: size.height, by: gap).forEach { y in
                    path.move(to: CGPoint(x: 0, y: y))
                    path.addLine(to: CGPoint(x: size.width, y: y))
                }
                context.stroke(path, with: .color(.white.opacity(0.018)), lineWidth: 0.5)
            }
        }
        .ignoresSafeArea()
    }
}

struct ControlRoomPanel: ViewModifier {
    var padding: CGFloat = 18
    var strong = false

    func body(content: Content) -> some View {
        content
            .padding(padding)
            .background(strong ? ControlRoomTheme.panelStrong : ControlRoomTheme.panel)
            .clipShape(RoundedRectangle(cornerRadius: 16, style: .continuous))
            .overlay {
                RoundedRectangle(cornerRadius: 16, style: .continuous)
                    .stroke(ControlRoomTheme.line, lineWidth: 1)
            }
    }
}

extension View {
    func controlRoomPanel(padding: CGFloat = 18, strong: Bool = false) -> some View {
        modifier(ControlRoomPanel(padding: padding, strong: strong))
    }
}

struct ControlRoomStatusDot: View {
    let color: Color

    var body: some View {
        Circle()
            .fill(color)
            .frame(width: 7, height: 7)
            .shadow(color: color.opacity(0.75), radius: 5)
    }
}

struct ControlRoomSignalBars: View {
    let level: Double

    @State private var displayLevel = 0.0
    @State private var animationTime = 0.0

    private let barCount = 80
    private static let frameTimer = Timer.publish(
        every: 1.0 / 60.0,
        on: .main,
        in: .common
    ).autoconnect()

    var body: some View {
        Canvas { context, size in
            let gap: CGFloat = 3
            let width = max(2, (size.width - gap * CGFloat(barCount - 1)) / CGFloat(barCount))

            for index in 0..<barCount {
                let variation = 0.48 + smoothNoise(index: index, time: animationTime) * 0.76
                let sample = min(1, displayLevel * variation)
                let height = max(3, size.height * CGFloat(sample))
                let rect = CGRect(
                    x: CGFloat(index) * (width + gap),
                    y: (size.height - height) / 2,
                    width: width,
                    height: height
                )
                let color = sample > 0.82 ? ControlRoomTheme.amber : ControlRoomTheme.mint
                context.fill(
                    Path(roundedRect: rect, cornerRadius: width / 2),
                    with: .color(color.opacity(0.48 + sample * 0.5))
                )
            }
        }
        .onReceive(Self.frameTimer) { _ in updateAnimation() }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(Text("实时输入信号"))
        .accessibilityValue(Text("电平 \(Int(level * 100))%"))
    }

    private func updateAnimation() {
        let target = min(1, max(0, level))
        let response = target > displayLevel ? 0.42 : 0.2
        displayLevel += (target - displayLevel) * response

        if displayLevel < 0.002 && target == 0 {
            displayLevel = 0
            return
        }
        animationTime += 1.0 / 60.0
    }

    private func smoothNoise(index: Int, time: Double) -> Double {
        let position = time * 5.2 + Double(index) * 0.754_877_666
        let lower = floor(position)
        let fraction = position - lower
        let eased = fraction * fraction * (3 - 2 * fraction)
        let seed = Double(index) * 97.13
        let first = unitHash(lower + seed)
        let second = unitHash(lower + 1 + seed)
        return first + (second - first) * eased
    }

    private func unitHash(_ value: Double) -> Double {
        let raw = sin(value * 12.9898) * 43_758.5453
        return raw - floor(raw)
    }
}

enum ControlRoomButtonTone {
    case primary
    case secondary
}

struct ControlRoomActionButtonStyle: ButtonStyle {
    var tone: ControlRoomButtonTone = .secondary

    @Environment(\.isEnabled) private var isEnabled

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(.system(size: 13, weight: .semibold, design: .rounded))
            .foregroundColor(foregroundColor)
            .padding(.horizontal, 14)
            .frame(height: 36)
            .background(backgroundColor(configuration: configuration))
            .clipShape(RoundedRectangle(cornerRadius: 9, style: .continuous))
            .scaleEffect(configuration.isPressed ? 0.98 : 1)
            .opacity(isEnabled ? 1 : 0.46)
            .animation(.easeOut(duration: 0.12), value: configuration.isPressed)
    }

    private var foregroundColor: Color {
        tone == .primary ? Color.black.opacity(0.78) : ControlRoomTheme.text
    }

    private func backgroundColor(configuration: Configuration) -> Color {
        switch tone {
        case .primary:
            return ControlRoomTheme.buttonPrimary.opacity(configuration.isPressed ? 0.72 : 1)
        case .secondary:
            return ControlRoomTheme.buttonSecondary.opacity(configuration.isPressed ? 0.65 : 1)
        }
    }
}

struct ControlRoomCheckboxToggleStyle: ToggleStyle {
    func makeBody(configuration: Configuration) -> some View {
        ControlRoomCheckbox(configuration: configuration)
    }
}

private struct ControlRoomCheckbox: View {
    let configuration: ToggleStyleConfiguration

    @Environment(\.isEnabled) private var isEnabled
    @State private var isHovering = false

    var body: some View {
        Button {
            configuration.isOn.toggle()
        } label: {
            HStack(spacing: 9) {
                ZStack {
                    RoundedRectangle(cornerRadius: 6, style: .continuous)
                        .fill(checkboxFill)
                    RoundedRectangle(cornerRadius: 6, style: .continuous)
                        .stroke(checkboxStroke, lineWidth: 1)
                    if configuration.isOn {
                        Image(systemName: "checkmark")
                            .font(.system(size: 11, weight: .heavy))
                            .foregroundColor(Color.black.opacity(0.76))
                    }
                }
                .frame(width: 20, height: 20)
                .shadow(
                    color: configuration.isOn ? ControlRoomTheme.mint.opacity(0.2) : .clear,
                    radius: 5,
                    x: 0,
                    y: 2
                )

                configuration.label
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .opacity(isEnabled ? 1 : 0.46)
        .onHover { isHovering = $0 }
        .animation(.easeOut(duration: 0.14), value: configuration.isOn)
        .animation(.easeOut(duration: 0.12), value: isHovering)
        .accessibilityValue(configuration.isOn ? "已选中" : "未选中")
    }

    private var checkboxFill: Color {
        if configuration.isOn { return ControlRoomTheme.mint }
        return Color.white.opacity(isHovering ? 0.1 : 0.055)
    }

    private var checkboxStroke: Color {
        if configuration.isOn { return ControlRoomTheme.mint.opacity(0.9) }
        return Color.white.opacity(isHovering ? 0.28 : 0.16)
    }
}

struct ControlRoomGroupBoxStyle: GroupBoxStyle {
    func makeBody(configuration: Configuration) -> some View {
        VStack(alignment: .leading, spacing: 12) {
            configuration.label
                .font(.system(size: 13, weight: .semibold, design: .rounded))
            configuration.content
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .controlRoomPanel(padding: 16)
    }
}
