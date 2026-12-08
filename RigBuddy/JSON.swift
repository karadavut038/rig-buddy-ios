import Foundation

/// A forgiving view over a parsed JSON value: missing keys and nulls read as empty values, like Android's optXxx().
struct J {
    let raw: Any?

    init(_ raw: Any?) {
        self.raw = raw
    }

    init(data: Data?) {
        if let data, let obj = try? JSONSerialization.jsonObject(with: data) {
            raw = obj
        } else {
            raw = nil
        }
    }

    subscript(_ key: String) -> J {
        J((raw as? [String: Any])?[key])
    }

    var isNull: Bool {
        raw == nil || raw is NSNull
    }

    var string: String {
        if let s = raw as? String { return s }
        if let n = raw as? NSNumber { return n.stringValue }
        return ""
    }

    var double: Double {
        (raw as? NSNumber)?.doubleValue ?? 0
    }

    var int: Int {
        (raw as? NSNumber)?.intValue ?? 0
    }

    var bool: Bool {
        (raw as? NSNumber)?.boolValue ?? false
    }

    /// nil when the value is null or missing.
    var optionalBool: Bool? {
        isNull ? nil : (raw as? NSNumber)?.boolValue
    }

    var stringMap: [String: String] {
        guard let d = raw as? [String: Any] else { return [:] }
        var out: [String: String] = [:]
        for (k, v) in d { out[k] = J(v).string }
        return out
    }
}
