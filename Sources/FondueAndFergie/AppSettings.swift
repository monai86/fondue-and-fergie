import Foundation

/// Persists user preferences & bunny positions across launches (UserDefaults).
@MainActor
enum AppSettings {
    private static let d = UserDefaults.standard

    private static func bool(_ key: String, default def: Bool) -> Bool {
        (d.object(forKey: key) as? NSNumber)?.boolValue ?? def
    }

    static var scale: Float {
        get { (d.object(forKey: "scale") as? NSNumber)?.floatValue ?? 1.0 }
        set { d.set(newValue, forKey: "scale") }
    }

    static var showOutline: Bool {
        get { bool("showOutline", default: true) }
        set { d.set(newValue, forKey: "showOutline") }
    }

    static var brushMode: Bool {
        get { bool("brushMode", default: false) }
        set { d.set(newValue, forKey: "brushMode") }
    }

    static var batterySaver: Bool {
        get { bool("batterySaver", default: true) }
        set { d.set(newValue, forKey: "batterySaver") }
    }

    static var hideWhenFullscreen: Bool {
        get { bool("hideWhenFullscreen", default: true) }
        set { d.set(newValue, forKey: "hideWhenFullscreen") }
    }

    static func isVisible(_ kind: BunnyKind) -> Bool {
        bool("visible_\(kind.rawValue)", default: true)
    }

    static func setVisible(_ kind: BunnyKind, _ value: Bool) {
        d.set(value, forKey: "visible_\(kind.rawValue)")
    }

    static func accessory(_ kind: BunnyKind) -> BunnyAccessory {
        guard let raw = d.string(forKey: "accessory_\(kind.rawValue)") else { return .none }
        return BunnyAccessory(rawValue: raw) ?? .none
    }

    static func setAccessory(_ kind: BunnyKind, _ value: BunnyAccessory) {
        d.set(value.rawValue, forKey: "accessory_\(kind.rawValue)")
    }

    static func position(_ kind: BunnyKind) -> SIMD2<Float>? {
        guard let arr = d.array(forKey: "position_\(kind.rawValue)") as? [NSNumber], arr.count == 2 else { return nil }
        let p = SIMD2<Float>(arr[0].floatValue, arr[1].floatValue)
        return (p.x.isFinite && p.y.isFinite) ? p : nil
    }

    static func setPosition(_ kind: BunnyKind, _ p: SIMD2<Float>) {
        d.set([NSNumber(value: p.x), NSNumber(value: p.y)], forKey: "position_\(kind.rawValue)")
    }
}
