import CoreLocation
import CoreMotion
import Foundation

/// Registra GPS, quota e curve. Continua anche a schermo spento.
final class Recorder: NSObject, ObservableObject, CLLocationManagerDelegate {
    @Published private(set) var isRecording = false
    @Published private(set) var startDate: Date?
    @Published private(set) var speed = 0.0
    @Published private(set) var altitude: Double?
    @Published private(set) var trail: [CLLocationCoordinate2D] = []
    @Published private(set) var summary: SessionSummary?
    @Published private(set) var current: SegmentStats?
    @Published private(set) var usingBoot = false
    @Published private(set) var weakGPS = false
    @Published var problem: String?

    let boot = BootSensor()
    let store = SessionStore()

    private let location = CLLocationManager()
    private let altimeter = CMAltimeter()
    private let phone = CMMotionManager()
    private var detector = TurnDetector()
    private var points: [TrackPoint] = []
    private var turns: [Turn] = []
    private var sessionID = UUID()
    private var wantsStart = false
    private var relativeAltitude: Double?
    private var altitudeOffset: Double?
    private var lastBootSample = Date.distantPast
    private var lastStats = Date.distantPast
    private var lastSave = Date.distantPast
    private var bootPoints = 0

    override init() {
        super.init()
        location.delegate = self
        location.desiredAccuracy = kCLLocationAccuracyBest
        location.distanceFilter = kCLDistanceFilterNone
        location.activityType = .otherNavigation
        location.pausesLocationUpdatesAutomatically = false
    }

    // MARK: Avvio e fine

    func start() {
        guard !isRecording else { return }
        switch location.authorizationStatus {
        case .notDetermined:
            wantsStart = true
            location.requestWhenInUseAuthorization()
        case .authorizedAlways, .authorizedWhenInUse:
            begin()
        default:
            problem = "Per registrare serve la posizione. Attivala per Carve nelle Impostazioni."
        }
    }

    private func begin() {
        wantsStart = false
        guard location.accuracyAuthorization == .fullAccuracy else {
            problem = "Attiva Posizione esatta per Carve nelle Impostazioni: con quella approssimativa il percorso non è utilizzabile."
            return
        }
        points = []; turns = []; trail = []; summary = nil; current = nil
        relativeAltitude = nil; altitudeOffset = nil; altitude = nil
        speed = 0; bootPoints = 0; weakGPS = false
        detector.reset()
        sessionID = UUID()
        startDate = Date(); lastSave = Date(); lastStats = .distantPast
        isRecording = true

        location.allowsBackgroundLocationUpdates = true
        location.showsBackgroundLocationIndicator = true
        location.startUpdatingLocation()

        if CMAltimeter.isRelativeAltitudeAvailable() {
            altimeter.startRelativeAltitudeUpdates(to: .main) { [weak self] d, _ in
                if let d { self?.relativeAltitude = d.relativeAltitude.doubleValue }
            }
        }
        boot.onSample = { [weak self] s in self?.fromBoot(s) }
        boot.start()
        if phone.isDeviceMotionAvailable {
            phone.deviceMotionUpdateInterval = 1.0 / 25
            phone.startDeviceMotionUpdates(to: .main) { [weak self] m, _ in
                if let m { self?.fromPhone(m) }
            }
        }
    }

    func stop() {
        guard isRecording else { return }
        location.stopUpdatingLocation()
        location.allowsBackgroundLocationUpdates = false
        altimeter.stopRelativeAltitudeUpdates()
        phone.stopDeviceMotionUpdates()
        boot.onSample = nil
        boot.stop()
        isRecording = false
        usingBoot = false
        save()
    }

    private func save() {
        guard points.count > 10, let startDate else { return }
        store.save(SkiSession(
            id: sessionID, start: startDate, end: points.last!.t, points: points, turns: turns,
            airPodsShare: Double(bootPoints) / Double(points.count)))
    }

    // MARK: Curve

    private func fromBoot(_ s: MotionSample) {
        if !usingBoot { usingBoot = true; detector.reset() }
        lastBootSample = Date()
        feed(s, edge: boot.calibration?.edge(gravity: s.gravity))
    }

    /// Riserva: se le AirPods si scollegano, le curve si contano con l'iPhone in tasca.
    private func fromPhone(_ m: CMDeviceMotion) {
        guard Date().timeIntervalSince(lastBootSample) > 3 else { return }
        if usingBoot { usingBoot = false; detector.reset() }
        feed(MotionSample(m), edge: nil)
    }

    private func feed(_ s: MotionSample, edge: Double?) {
        let yaw = TurnDetector.yawRate(rotation: s.rotation, gravity: s.gravity)
        guard let r = detector.process(t: s.t, yawRate: yaw, edge: edge, g: s.g), speed > 1.5 else { return }
        turns.append(Turn(t: Date(), duration: r.duration, isLeft: r.isLeft, maxEdge: r.maxEdge, maxG: r.maxG))
    }

    // MARK: Posizione

    func locationManagerDidChangeAuthorization(_ manager: CLLocationManager) {
        guard wantsStart, manager.authorizationStatus != .notDetermined else { return }
        wantsStart = false
        start()
    }

    func locationManager(_ manager: CLLocationManager, didUpdateLocations locations: [CLLocation]) {
        guard isRecording else { return }
        for l in locations { add(l) }

        let now = Date()
        if now.timeIntervalSince(lastStats) > 5 {
            lastStats = now
            let all = Analysis.allStats(points, turns)
            current = all.last
            summary = Analysis.summary(SkiSession(
                id: sessionID, start: startDate ?? now, end: now, points: points, turns: turns, airPodsShare: 0))
        }
        // Salvataggio ogni minuto: se il telefono si spegne per il freddo non perdi la giornata.
        if now.timeIntervalSince(lastSave) > 60 {
            lastSave = now
            save()
        }
    }

    private func add(_ l: CLLocation) {
        guard l.timestamp >= (startDate ?? .distantPast), l.horizontalAccuracy >= 0 else { return }
        weakGPS = l.horizontalAccuracy > 30
        guard !weakGPS, l.timestamp > (points.last?.t ?? .distantPast) else { return }

        // Il GPS dà la quota di partenza, il barometro le variazioni (molto più precise).
        if altitudeOffset == nil, let rel = relativeAltitude, l.verticalAccuracy > 0, l.verticalAccuracy < 20 {
            altitudeOffset = l.altitude - rel
        }
        let alt: Double
        if let o = altitudeOffset, let rel = relativeAltitude { alt = o + rel }
        else if l.verticalAccuracy > 0 { alt = l.altitude }
        else { return }

        speed = max(0, l.speed)
        altitude = alt
        points.append(TrackPoint(
            t: l.timestamp, lat: l.coordinate.latitude, lon: l.coordinate.longitude, alt: alt, speed: speed))
        if usingBoot { bootPoints += 1 }
        if let p = trail.last, Geo.distance(p.latitude, p.longitude, l.coordinate.latitude, l.coordinate.longitude) < 8 { return }
        trail.append(l.coordinate)
    }

    func locationManager(_ manager: CLLocationManager, didFailWithError error: Error) {
        if (error as? CLError)?.code == .denied {
            stop()
            problem = "Il permesso per la posizione è stato tolto: registrazione chiusa e salvata."
        }
    }
}
