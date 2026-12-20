import Foundation

struct AccessCode: Codable, Identifiable {
    var id = UUID()
    var name: String
    var code: String
    var maxUses: Int = 0          // 0 = без лимита
    var used: Int = 0
    var expiresAt: Date? = nil
    var uid: String? = nil        // NFC-карта

    var isValid: Bool {
        (maxUses == 0 || used < maxUses) && (expiresAt == nil || expiresAt! > Date())
    }

    var summary: String {
        var s = (uid != nil ? "Карта …\(uid!.suffix(4))" : "Код \(code)") + " · " + (maxUses == 0 ? "без лимита" : "\(used)/\(maxUses)")
        if let e = expiresAt { s += " · до " + e.formatted(date: .abbreviated, time: .shortened) }
        if !isValid { s += " · недействителен" }
        return s
    }
}

final class Store: ObservableObject {
    enum Result { case admin, ok, denied }

    @Published var codes: [AccessCode] {
        didSet { if let d = try? JSONEncoder().encode(codes) { UserDefaults.standard.set(d, forKey: "codes") } }
    }
    @Published var adminCode: String {
        didSet { UserDefaults.standard.set(adminCode, forKey: "admin") }
    }
    @Published var allowFinger: Bool { didSet { UserDefaults.standard.set(allowFinger, forKey: "mF") } }
    @Published var allowCode: Bool { didSet { UserDefaults.standard.set(allowCode, forKey: "mC") } }
    @Published var allowQR: Bool { didSet { UserDefaults.standard.set(allowQR, forKey: "mQ") } }
    @Published var allowNDEF: Bool { didSet { UserDefaults.standard.set(allowNDEF, forKey: "mN") } }
    @Published var autoMethod: String { didSet { UserDefaults.standard.set(autoMethod, forKey: "autoM") } }
    @Published var lockEnabled: Bool { didSet { UserDefaults.standard.set(lockEnabled, forKey: "lockOn") } }
    @Published var maxAttempts: Int { didSet { UserDefaults.standard.set(maxAttempts, forKey: "maxAtt") } }
    @Published var lockSeconds: Int { didSet { UserDefaults.standard.set(lockSeconds, forKey: "lockSec") } }
    @Published var escalate: Bool { didSet { UserDefaults.standard.set(escalate, forKey: "esc") } }
    @Published var lockUntil: Date? = nil {
        didSet { UserDefaults.standard.set(lockUntil?.timeIntervalSince1970 ?? 0, forKey: "lockUntil") }
    }
    private var fails = 0
    private var lockLevel = 0
    @Published var autoScan: Bool {
        didSet { UserDefaults.standard.set(autoScan, forKey: "auto") }
    }
    @Published var openSeconds: Double {
        didSet { UserDefaults.standard.set(openSeconds, forKey: "sec") }
    }

    init() {
        let d = UserDefaults.standard
        adminCode = d.string(forKey: "admin") ?? "0000"
        allowFinger = d.object(forKey: "mF") as? Bool ?? true
        allowCode = d.object(forKey: "mC") as? Bool ?? true
        allowQR = d.object(forKey: "mQ") as? Bool ?? true
        allowNDEF = d.object(forKey: "mN") as? Bool ?? true
        autoMethod = d.string(forKey: "autoM") ?? "finger"
        lockEnabled = d.object(forKey: "lockOn") as? Bool ?? true
        maxAttempts = d.object(forKey: "maxAtt") as? Int ?? 3
        lockSeconds = d.object(forKey: "lockSec") as? Int ?? 30
        escalate = d.bool(forKey: "esc")
        let t = d.double(forKey: "lockUntil")
        lockUntil = t > 0 ? Date(timeIntervalSince1970: t) : nil
        autoScan = d.bool(forKey: "auto")
        openSeconds = d.object(forKey: "sec") as? Double ?? 5
        if let data = d.data(forKey: "codes"),
           let c = try? JSONDecoder().decode([AccessCode].self, from: data) {
            codes = c
        } else {
            codes = []
        }
    }

    func check(_ s: String) -> Result {
        if s == adminCode { return .admin }
        if let i = codes.firstIndex(where: { $0.uid == nil && $0.code == s && $0.isValid }) {
            codes[i].used += 1
            return .ok
        }
        return .denied
    }

    func checkCard(_ uid: String) -> Bool {
        guard let i = codes.firstIndex(where: { $0.uid == uid && $0.isValid }) else { return false }
        codes[i].used += 1
        return true
    }

    func registerFail() {
        guard lockEnabled else { return }
        fails += 1
        if fails >= maxAttempts {
            let mult = escalate ? (1 << min(lockLevel, 6)) : 1
            lockUntil = Date().addingTimeInterval(Double(lockSeconds * mult))
            lockLevel += 1
            fails = 0
        }
    }

    func registerSuccess() { fails = 0; lockLevel = 0; lockUntil = nil }
}
