import CoreMotion
import Foundation

struct MotionSample {
    var t: TimeInterval
    var rotation: Vec3
    var gravity: Vec3
    /// Accelerazione totale in G.
    var g: Double

    init(_ m: CMDeviceMotion) {
        t = m.timestamp
        rotation = Vec3(x: m.rotationRate.x, y: m.rotationRate.y, z: m.rotationRate.z)
        gravity = Vec3(x: m.gravity.x, y: m.gravity.y, z: m.gravity.z)
        g = (gravity + Vec3(x: m.userAcceleration.x, y: m.userAcceleration.y, z: m.userAcceleration.z)).length
    }
}

/// Legge i sensori di movimento della AirPod fissata alla gamba.
final class BootSensor: NSObject, ObservableObject, CMHeadphoneMotionManagerDelegate {
    @Published private(set) var isReceiving = false
    @Published private(set) var side = ""
    @Published private(set) var edge: Double?
    @Published private(set) var message: String?
    @Published private(set) var calibration: BootCalibration?

    /// Chiamata sul thread principale per ogni campione.
    var onSample: ((MotionSample) -> Void)?

    private let manager = CMHeadphoneMotionManager()
    private var lastSample = Date.distantPast
    private var lastPublish = Date.distantPast
    private var watchdog: Timer?
    private var recent: [MotionSample] = []
    private var users = 0
    private let key = "bootCalibration"

    override init() {
        super.init()
        manager.delegate = self
        if let d = UserDefaults.standard.data(forKey: key) {
            calibration = try? JSONDecoder().decode(BootCalibration.self, from: d)
        }
    }

    /// Più schermate possono usare il sensore: si spegne quando nessuna lo usa più.
    func start() {
        users += 1
        guard users == 1 else { return }
        guard manager.isDeviceMotionAvailable else {
            message = "Questo iPhone non può leggere i movimenti delle AirPods."
            return
        }
        let auth = CMHeadphoneMotionManager.authorizationStatus()
        if auth == .denied || auth == .restricted {
            message = "Permesso negato: attiva Movimento e fitness per Carve nelle Impostazioni."
            return
        }
        message = nil
        manager.startDeviceMotionUpdates(to: .main) { [weak self] motion, error in
            guard let self else { return }
            if let motion { self.handle(motion) }
            else if let error { self.message = error.localizedDescription }
        }
        watchdog = Timer.scheduledTimer(withTimeInterval: 1, repeats: true) { [weak self] _ in
            guard let self, self.isReceiving, Date().timeIntervalSince(self.lastSample) > 2 else { return }
            self.isReceiving = false
            self.edge = nil
        }
    }

    func stop() {
        users = max(0, users - 1)
        guard users == 0 else { return }
        manager.stopDeviceMotionUpdates()
        watchdog?.invalidate(); watchdog = nil
        isReceiving = false; edge = nil; recent = []
    }

    private func handle(_ m: CMDeviceMotion) {
        let s = MotionSample(m)
        lastSample = Date()
        recent.append(s)
        recent.removeAll { s.t - $0.t > 2 }
        onSample?(s)

        guard Date().timeIntervalSince(lastPublish) > 0.15 else { return }
        lastPublish = Date()
        if !isReceiving { isReceiving = true; message = nil }
        let name: String
        switch m.sensorLocation {
        case .headphoneLeft: name = "sinistra"
        case .headphoneRight: name = "destra"
        default: name = ""
        }
        if side != name { side = name }
        edge = calibration?.edge(gravity: s.gravity)
    }

    /// Media della gravità negli ultimi 2 secondi, nil se la gamba si muoveva.
    func steadyPose() -> Vec3? {
        guard isReceiving, recent.count >= 20,
              !recent.contains(where: { $0.rotation.length > 0.35 }) else { return nil }
        return recent.reduce(Vec3(x: 0, y: 0, z: 0)) { $0 + $1.gravity } * (1 / Double(recent.count))
    }

    func save(_ c: BootCalibration) {
        calibration = c
        UserDefaults.standard.set(try? JSONEncoder().encode(c), forKey: key)
    }

    func headphoneMotionManagerDidConnect(_ manager: CMHeadphoneMotionManager) {}
    func headphoneMotionManagerDidDisconnect(_ manager: CMHeadphoneMotionManager) {
        DispatchQueue.main.async { self.isReceiving = false; self.edge = nil }
    }
}
