import Foundation

enum SPJITHelperOperation: String, Codable {
    case queryStatus
    case prepare
    case enable
    case resetDDI
}

struct SPJITHelperRequest: Codable {
    static let itemKey = "com.dokmenkaan.steampocket.jit.request"

    let operation: SPJITHelperOperation
    let targetPID: Int32?
    let pairingData: Data?
    let forceScript: Bool
    let connectionTimeout: Double

    init(
        operation: SPJITHelperOperation,
        targetPID: Int32? = nil,
        pairingData: Data? = nil,
        forceScript: Bool = false,
        connectionTimeout: Double = 8.0
    ) {
        self.operation = operation
        self.targetPID = targetPID
        self.pairingData = pairingData
        self.forceScript = forceScript
        self.connectionTimeout = connectionTimeout
    }
}

enum SPJITReadinessKind: String, Codable {
    case ready
    case unreachable
    case notReady
    case unknown
}

struct SPJITHelperResponse: Codable {
    static let itemKey = "com.dokmenkaan.steampocket.jit.response"

    let success: Bool
    let readiness: SPJITReadinessKind
    let message: String
    let txmPresent: Bool?
    let logs: [String]
}
