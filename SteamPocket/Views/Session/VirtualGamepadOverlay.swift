import SwiftUI

struct VirtualGamepadOverlay: View {
    @ObservedObject var gamepad: GamepadManager
    var opacity: Double = 0.72

    var body: some View {
        VStack {
            // Top shoulder & trigger buttons (L2/L1 ... R1/R2)
            HStack {
                HStack(spacing: 8) {
                    ShoulderButton(label: "L2", gamepad: gamepad)
                    ShoulderButton(label: "L1", gamepad: gamepad)
                }
                Spacer()
                HStack(spacing: 8) {
                    ShoulderButton(label: "R1", gamepad: gamepad)
                    ShoulderButton(label: "R2", gamepad: gamepad)
                }
            }
            .padding(.horizontal, 16)
            .padding(.top, 52)

            Spacer()

            // Bottom main controls: Left Stick + D-Pad | Start/Select | Right Stick + ABXY
            HStack(alignment: .bottom) {
                VStack(spacing: 12) {
                    VirtualDPad(gamepad: gamepad)
                    VirtualAnalogStick(label: "L", isLeft: true, gamepad: gamepad)
                }

                Spacer()

                HStack(spacing: 14) {
                    PillMenuButton(label: "SELECT", gamepad: gamepad)
                    PillMenuButton(label: "STEAM", gamepad: gamepad, accent: SPTheme.accent)
                    PillMenuButton(label: "START", gamepad: gamepad)
                }
                .padding(.bottom, 10)

                Spacer()

                VStack(spacing: 12) {
                    VirtualFaceButtons(gamepad: gamepad)
                    VirtualAnalogStick(label: "R", isLeft: false, gamepad: gamepad)
                }
            }
            .padding(.horizontal, 18)
            .padding(.bottom, 18)
        }
        .opacity(opacity)
    }
}

private struct ShoulderButton: View {
    let label: String
    @ObservedObject var gamepad: GamepadManager
    @State private var isPressed = false

    var body: some View {
        Text(label)
            .font(.caption.weight(.bold))
            .foregroundColor(isPressed ? .black : SPTheme.textPrimary)
            .frame(width: 58, height: 32)
            .background(isPressed ? SPTheme.accent : SPTheme.surfaceElevated.opacity(0.85))
            .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
            .overlay(
                RoundedRectangle(cornerRadius: 10, style: .continuous)
                    .stroke(Color.white.opacity(0.25), lineWidth: 1)
            )
            .gesture(
                DragGesture(minimumDistance: 0)
                    .onChanged { _ in
                        if !isPressed {
                            isPressed = true
                            gamepad.setVirtualButton(label, pressed: true)
                        }
                    }
                    .onEnded { _ in
                        isPressed = false
                        gamepad.setVirtualButton(label, pressed: false)
                    }
            )
    }
}

private struct PillMenuButton: View {
    let label: String
    @ObservedObject var gamepad: GamepadManager
    var accent: Color = SPTheme.textPrimary
    @State private var isPressed = false

    var body: some View {
        Text(label)
            .font(.system(size: 10, weight: .bold))
            .foregroundColor(isPressed ? .black : accent)
            .padding(.horizontal, 12)
            .padding(.vertical, 7)
            .background(isPressed ? accent : SPTheme.surface.opacity(0.85))
            .clipShape(Capsule())
            .overlay(Capsule().stroke(accent.opacity(0.45), lineWidth: 1))
            .gesture(
                DragGesture(minimumDistance: 0)
                    .onChanged { _ in
                        if !isPressed {
                            isPressed = true
                            gamepad.setVirtualButton(label, pressed: true)
                        }
                    }
                    .onEnded { _ in
                        isPressed = false
                        gamepad.setVirtualButton(label, pressed: false)
                    }
            )
    }
}

private struct VirtualDPad: View {
    @ObservedObject var gamepad: GamepadManager

    var body: some View {
        VStack(spacing: 3) {
            dpadButton("UP", icon: "chevron.up")
            HStack(spacing: 3) {
                dpadButton("LEFT", icon: "chevron.left")
                Color.clear.frame(width: 34, height: 34)
                dpadButton("RIGHT", icon: "chevron.right")
            }
            dpadButton("DOWN", icon: "chevron.down")
        }
    }

    private func dpadButton(_ key: String, icon: String) -> some View {
        FaceTouchButton(key: key, color: SPTheme.textPrimary, size: 36, gamepad: gamepad) {
            Image(systemName: icon)
                .font(.caption.weight(.bold))
        }
    }
}

private struct VirtualFaceButtons: View {
    @ObservedObject var gamepad: GamepadManager

    var body: some View {
        VStack(spacing: 4) {
            FaceTouchButton(key: "Y", color: SPTheme.warning, size: 42, gamepad: gamepad) {
                Text("Y").font(.subheadline.weight(.black))
            }
            HStack(spacing: 28) {
                FaceTouchButton(key: "X", color: SPTheme.accent, size: 42, gamepad: gamepad) {
                    Text("X").font(.subheadline.weight(.black))
                }
                FaceTouchButton(key: "B", color: SPTheme.danger, size: 42, gamepad: gamepad) {
                    Text("B").font(.subheadline.weight(.black))
                }
            }
            FaceTouchButton(key: "A", color: SPTheme.success, size: 42, gamepad: gamepad) {
                Text("A").font(.subheadline.weight(.black))
            }
        }
    }
}

private struct FaceTouchButton<Label: View>: View {
    let key: String
    let color: Color
    let size: CGFloat
    @ObservedObject var gamepad: GamepadManager
    @ViewBuilder let label: () -> Label
    @State private var isPressed = false

    var body: some View {
        label()
            .foregroundColor(isPressed ? .black : color)
            .frame(width: size, height: size)
            .background(isPressed ? color : SPTheme.surfaceElevated.opacity(0.85))
            .clipShape(Circle())
            .overlay(Circle().stroke(color.opacity(0.55), lineWidth: 1.4))
            .scaleEffect(isPressed ? 0.92 : 1.0)
            .gesture(
                DragGesture(minimumDistance: 0)
                    .onChanged { _ in
                        if !isPressed {
                            isPressed = true
                            gamepad.setVirtualButton(key, pressed: true)
                        }
                    }
                    .onEnded { _ in
                        isPressed = false
                        gamepad.setVirtualButton(key, pressed: false)
                    }
            )
    }
}

private struct VirtualAnalogStick: View {
    let label: String
    let isLeft: Bool
    @ObservedObject var gamepad: GamepadManager

    @State private var offset: CGSize = .zero
    private let radius: CGFloat = 44

    var body: some View {
        ZStack {
            Circle()
                .fill(SPTheme.surface.opacity(0.75))
                .frame(width: radius * 2, height: radius * 2)
                .overlay(Circle().stroke(Color.white.opacity(0.22), lineWidth: 1.2))

            Circle()
                .fill(SPTheme.accent.opacity(0.85))
                .frame(width: 40, height: 40)
                .overlay(
                    Text(label)
                        .font(.caption2.weight(.black))
                        .foregroundColor(.black)
                )
                .offset(offset)
        }
        .gesture(
            DragGesture(minimumDistance: 0)
                .onChanged { value in
                    let dx = value.translation.width
                    let dy = value.translation.height
                    let dist = sqrt(dx * dx + dy * dy)
                    let maxDist = radius - 14
                    let clamped = min(dist, maxDist)
                    let angle = atan2(dy, dx)
                    let cx = cos(angle) * clamped
                    let cy = sin(angle) * clamped
                    offset = CGSize(width: cx, height: cy)

                    let normX = Float(cx / maxDist)
                    let normY = Float(-cy / maxDist)
                    gamepad.setVirtualStick(isLeft: isLeft, x: normX, y: normY)
                }
                .onEnded { _ in
                    withAnimation(.spring(response: 0.2, dampingFraction: 0.7)) {
                        offset = .zero
                    }
                    gamepad.setVirtualStick(isLeft: isLeft, x: 0, y: 0)
                }
        )
    }
}
