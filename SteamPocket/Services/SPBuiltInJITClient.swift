import Darwin
import Foundation

@objc private protocol SPNSExtensionClassShim {
    @objc(extensionWithIdentifier:error:)
    func `extension`(withIdentifier identifier: String) throws -> AnyObject
}

@objc private protocol SPNSExtensionShim {
    @objc(beginExtensionRequestWithInputItems:completion:)
    func beginExtensionRequest(withInputItems items: [Any], completion: @escaping (NSUUID?) -> Void)
    @objc(pidForRequestIdentifier:)
    func pid(forRequestIdentifier identifier: NSUUID) -> Int32
    @objc(setRequestCompletionBlock:)
    func setRequestCompletionBlock(_ block: @escaping (NSUUID?, [Any]?) -> Void)
    @objc(setRequestCancellationBlock:)
    func setRequestCancellationBlock(_ block: @escaping (NSUUID?, NSError?) -> Void)
    @objc(setRequestInterruptionBlock:)
    func setRequestInterruptionBlock(_ block: @escaping (NSUUID?) -> Void)
}

/// Host-side coordinator that spawns PlugIns/SteamPocketJITHelper.appex as a separate process
/// so StikJIT can debug this host process without deadlocking.
@MainActor
final class SPBuiltInJITClient {
    static let shared = SPBuiltInJITClient()
    static let helperExtensionName = "SteamPocketJITHelper.appex"

    private var activeRequests: [ActiveHelperCall] = []

    private init() {}

    /// Dynamically resolves the helper extension bundle ID as re-signed by SideStore/AltStore/Sideloadly.
    var helperBundleIdentifier: String? {
        guard let url = Bundle.main.builtInPlugInsURL?.appendingPathComponent(Self.helperExtensionName) else {
            return nil
        }
        return Bundle(url: url)?.bundleIdentifier
    }

    var availabilityError: String? {
#if targetEnvironment(simulator)
        return "Dahili StikJIT yalnızca fiziksel iOS cihazlarda çalışır."
#else
        if #unavailable(iOS 17.4) {
            return "Dahili StikJIT için iOS 17.4 veya üzeri gerekir."
        }
        if sp_is_running_in_live_container() {
            return "LiveContainer içinde Dahili StikJIT kullanılamaz (uygulama uzantısı başlatılamaz). StikDebug yöntemini seçip LiveContainer ayarlarında 'Use LiveContainer's Bundle ID' seçeneğini açın."
        }
        if helperBundleIdentifier == nil {
            return "SteamPocketJITHelper.appex bu kurulumda bulunamadı. SideStore/AltStore ile yüklerken 'Keep App Extensions' seçeneğini açık bırakın veya StikDebug kullanın."
        }
        return nil
#endif
    }

    var isAvailable: Bool {
        availabilityError == nil
    }

    func send(
        _ request: SPJITHelperRequest,
        onHelperStarted: @escaping (Int32) -> Void = { _ in }
    ) async throws -> SPJITHelperResponse {
        if let reason = availabilityError {
            throw NSError(domain: "SPBuiltInJITClient", code: 1, userInfo: [NSLocalizedDescriptionKey: reason])
        }
        guard let identifier = helperBundleIdentifier else {
            throw NSError(domain: "SPBuiltInJITClient", code: 2, userInfo: [NSLocalizedDescriptionKey: "Helper uzantısı bulunamadı."])
        }

        if NSClassFromString("NSExtension") == nil {
            _ = dlopen("/System/Library/Frameworks/ExtensionFoundation.framework/ExtensionFoundation", RTLD_NOW)
        }
        guard let extClass = NSClassFromString("NSExtension") else {
            throw NSError(domain: "SPBuiltInJITClient", code: 3, userInfo: [NSLocalizedDescriptionKey: "iOS ExtensionFoundation NSExtension API'sine erişilemedi."])
        }

        let factory = unsafeBitCast(extClass as AnyObject, to: SPNSExtensionClassShim.self)
        let extObj: AnyObject
        do {
            extObj = try factory.extension(withIdentifier: identifier)
        } catch {
            throw NSError(
                domain: "SPBuiltInJITClient",
                code: 4,
                userInfo: [NSLocalizedDescriptionKey: "JIT Helper (\(identifier)) başlatılamadı: \(error.localizedDescription). SideStore/AltStore kurulumunda 'Keep App Extensions' açık olmalıdır."]
            )
        }

        let payload = try JSONEncoder().encode(request)
        let callID = UUID()

        return try await withCheckedThrowingContinuation { continuation in
            let call = ActiveHelperCall(id: callID, extensionObject: extObj) { [weak self] result in
                Task { @MainActor in
                    self?.activeRequests.removeAll { $0.id == callID }
                    switch result {
                    case .success(let response):
                        continuation.resume(returning: response)
                    case .failure(let error):
                        continuation.resume(throwing: error)
                    }
                }
            }
            self.activeRequests.append(call)
            call.start(payload: payload, onHelperStarted: onHelperStarted)
        }
    }
}

private final class ActiveHelperCall {
    let id: UUID
    private let extensionObject: AnyObject
    private let shim: SPNSExtensionShim
    private var completion: ((Result<SPJITHelperResponse, Error>) -> Void)?

    init(id: UUID, extensionObject: AnyObject, completion: @escaping (Result<SPJITHelperResponse, Error>) -> Void) {
        self.id = id
        self.extensionObject = extensionObject
        self.shim = unsafeBitCast(extensionObject, to: SPNSExtensionShim.self)
        self.completion = completion
    }

    func start(payload: Data, onHelperStarted: @escaping (Int32) -> Void) {
        shim.setRequestCompletionBlock { [weak self] _, items in
            let userInfo = (items?.first as? NSExtensionItem)?.userInfo
            let data = userInfo?[SPJITHelperResponse.itemKey] as? Data
            if let data, let decoded = try? JSONDecoder().decode(SPJITHelperResponse.self, from: data) {
                self?.finish(.success(decoded))
            } else {
                self?.finish(.failure(NSError(
                    domain: "SPBuiltInJITClient",
                    code: 5,
                    userInfo: [NSLocalizedDescriptionKey: "JIT Helper yanıt döndürmeden sonlandı."]
                )))
            }
        }

        shim.setRequestCancellationBlock { [weak self] _, error in
            let msg = error?.localizedDescription ?? "İstek iptal edildi."
            self?.finish(.failure(NSError(
                domain: "SPBuiltInJITClient",
                code: 6,
                userInfo: [NSLocalizedDescriptionKey: "JIT Helper iptal edildi: \(msg)"]
            )))
        }

        shim.setRequestInterruptionBlock { [weak self] _ in
            self?.finish(.failure(NSError(
                domain: "SPBuiltInJITClient",
                code: 7,
                userInfo: [NSLocalizedDescriptionKey: "JIT Helper bağlantısı beklenmedik şekilde kesildi. Tekrar deneyin."]
            )))
        }

        let item = NSExtensionItem()
        item.userInfo = [SPJITHelperRequest.itemKey: payload]
        shim.beginExtensionRequest(withInputItems: [item]) { [weak self] requestID in
            guard let self else { return }
            guard let requestID else {
                self.finish(.failure(NSError(
                    domain: "SPBuiltInJITClient",
                    code: 8,
                    userInfo: [NSLocalizedDescriptionKey: "JIT Helper başlatılamadı. SideStore/AltStore üzerinde 'Keep App Extensions' seçeneğinin açık olduğundan emin olun."]
                )))
                return
            }
            let helperPID = self.shim.pid(forRequestIdentifier: requestID)
            DispatchQueue.main.async {
                onHelperStarted(helperPID)
            }
        }
    }

    private func finish(_ result: Result<SPJITHelperResponse, Error>) {
        guard let cb = completion else { return }
        completion = nil
        cb(result)
    }
}
