import Foundation
import GameController
import UIKit

struct GamepadInputState: Codable, Equatable {
    var leftStickX: Float = 0
    var leftStickY: Float = 0
    var rightStickX: Float = 0
    var rightStickY: Float = 0
    var leftTrigger: Float = 0
    var rightTrigger: Float = 0
    var buttons: Set<String> = []
}

@MainActor
final class GamepadManager: ObservableObject {
    @Published var state = GamepadInputState()
    @Published private(set) var connectedControllers: [String] = []
    @Published private(set) var bridgeConnected = false
    @Published private(set) var lastEventSummary: String = "Kontrolcü hazır"

    private var webSocketTask: URLSessionWebSocketTask?
    private let impactLight = UIImpactFeedbackGenerator(style: .light)
    private let impactMedium = UIImpactFeedbackGenerator(style: .medium)

    init() {
        impactLight.prepare()
        impactMedium.prepare()
        observeHardwareControllers()
        refreshConnectedControllers()
    }

    private func observeHardwareControllers() {
        NotificationCenter.default.addObserver(
            forName: .GCControllerDidConnect,
            object: nil,
            queue: .main
        ) { [weak self] _ in
            Task { @MainActor in
                self?.refreshConnectedControllers()
            }
        }

        NotificationCenter.default.addObserver(
            forName: .GCControllerDidDisconnect,
            object: nil,
            queue: .main
        ) { [weak self] _ in
            Task { @MainActor in
                self?.refreshConnectedControllers()
            }
        }
    }

    func refreshConnectedControllers() {
        let controllers = GCController.controllers()
        connectedControllers = controllers.map { $0.vendorName ?? "MFi / Bluetooth Kontrolcü" }

        for controller in controllers {
            bind(controller: controller)
        }
    }

    private func bind(controller: GCController) {
        guard let gp = controller.extendedGamepad else { return }

        gp.valueChangedHandler = { [weak self] gamepad, _ in
            Task { @MainActor in
                guard let self else { return }
                self.state.leftStickX = gamepad.leftThumbstick.xAxis.value
                self.state.leftStickY = gamepad.leftThumbstick.yAxis.value
                self.state.rightStickX = gamepad.rightThumbstick.xAxis.value
                self.state.rightStickY = gamepad.rightThumbstick.yAxis.value
                self.state.leftTrigger = gamepad.leftTrigger.value
                self.state.rightTrigger = gamepad.rightTrigger.value

                var active: Set<String> = []
                if gamepad.buttonA.isPressed { active.insert("A") }
                if gamepad.buttonB.isPressed { active.insert("B") }
                if gamepad.buttonX.isPressed { active.insert("X") }
                if gamepad.buttonY.isPressed { active.insert("Y") }
                if gamepad.leftShoulder.isPressed { active.insert("L1") }
                if gamepad.rightShoulder.isPressed { active.insert("R1") }
                if gamepad.dpad.up.isPressed { active.insert("UP") }
                if gamepad.dpad.down.isPressed { active.insert("DOWN") }
                if gamepad.dpad.left.isPressed { active.insert("LEFT") }
                if gamepad.dpad.right.isPressed { active.insert("RIGHT") }
                if gamepad.buttonMenu.isPressed { active.insert("START") }
                if gamepad.buttonOptions?.isPressed == true { active.insert("SELECT") }
                self.state.buttons = active

                self.lastEventSummary = active.isEmpty ? "Analog hareket" : "Fiziksel kol: \(active.sorted().joined(separator: "+"))"
                self.sendStateOverBridge()
            }
        }
    }

    // MARK: - Virtual Touch Gamepad Actions

    func setVirtualButton(_ name: String, pressed: Bool) {
        if pressed {
            if !state.buttons.contains(name) {
                impactLight.impactOccurred()
            }
            state.buttons.insert(name)
            if name == "L2" { state.leftTrigger = 1.0 }
            if name == "R2" { state.rightTrigger = 1.0 }
            lastEventSummary = "Tuş basıldı: \(name)"
        } else {
            state.buttons.remove(name)
            if name == "L2" { state.leftTrigger = 0.0 }
            if name == "R2" { state.rightTrigger = 0.0 }
        }
        sendStateOverBridge()
    }

    func setVirtualStick(isLeft: Bool, x: Float, y: Float) {
        let clampedX = max(-1.0, min(1.0, x))
        let clampedY = max(-1.0, min(1.0, y))
        if isLeft {
            state.leftStickX = clampedX
            state.leftStickY = clampedY
        } else {
            state.rightStickX = clampedX
            state.rightStickY = clampedY
        }
        sendStateOverBridge()
    }

    // MARK: - Local WebSocket Gamepad Bridge (for UTM / Linux Wine Host)

    func connectBridge(urlString: String) {
        disconnectBridge()
        guard let url = URL(string: urlString),
              url.scheme == "ws" || url.scheme == "wss" else {
            return
        }

        let task = URLSession.shared.webSocketTask(with: url)
        self.webSocketTask = task
        task.resume()
        bridgeConnected = true
        lastEventSummary = "Gamepad köprüsü bağlandı (\(url.host ?? "localhost"))"
        listenBridge(task)
    }

    func disconnectBridge() {
        webSocketTask?.cancel(with: .normalClosure, reason: nil)
        webSocketTask = nil
        bridgeConnected = false
    }

    private func listenBridge(_ task: URLSessionWebSocketTask) {
        task.receive { [weak self] result in
            Task { @MainActor in
                switch result {
                case .success:
                    self?.listenBridge(task)
                case .failure:
                    self?.bridgeConnected = false
                }
            }
        }
    }

    private func sendStateOverBridge() {
        guard let task = webSocketTask, bridgeConnected else { return }
        guard let data = try? JSONEncoder().encode(state),
              let json = String(data: data, encoding: .utf8) else {
            return
        }
        task.send(.string(json)) { _ in }
    }
}
