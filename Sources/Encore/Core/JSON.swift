import Foundation

/// Forgiving access to JSON from sites that change their shape without notice.
/// A missing or differently typed value is nil, never a crash or a failed decode.
struct JSON {
    let raw: Any?

    init(_ raw: Any?) {
        self.raw = raw is NSNull ? nil : raw
    }

    init(data: Data) throws {
        self.init(try JSONSerialization.jsonObject(with: data, options: [.fragmentsAllowed]))
    }

    init(text: String) throws {
        try self.init(data: Data(text.utf8))
    }

    subscript(key: String) -> JSON {
        JSON((raw as? [String: Any])?[key])
    }

    subscript(index: Int) -> JSON {
        guard let list = raw as? [Any], list.indices.contains(index) else { return JSON(nil) }
        return JSON(list[index])
    }

    var exists: Bool { raw != nil }
    var string: String? { raw as? String }
    var number: Double? {
        guard let value = raw as? NSNumber else { return nil }
        return value.doubleValue.isFinite ? value.doubleValue : nil
    }
    var int: Int? {
        guard let number, abs(number) < 9e15 else { return nil }
        return Int(number)
    }
    var bool: Bool? { (raw as? NSNumber)?.boolValue }
    var array: [JSON] { (raw as? [Any])?.map(JSON.init) ?? [] }
    var keys: [String] { (raw as? [String: Any]).map { Array($0.keys) } ?? [] }

    /// Every value stored under one of `keys`, at any depth, in document order for arrays.
    func all(_ keys: String..., limit: Int = 200) -> [JSON] {
        var found: [JSON] = []
        func walk(_ value: Any) {
            guard found.count < limit else { return }
            if let object = value as? [String: Any] {
                for key in keys { if let hit = object[key] { found.append(JSON(hit)) } }
                for (name, child) in object where !keys.contains(name) { walk(child) }
            } else if let list = value as? [Any] {
                for child in list { walk(child) }
            }
        }
        if let raw { walk(raw) }
        return found
    }
}

/// One entry of a saved list. An entry this version can't read is skipped, so the rest survive.
struct Lenient<Value: Decodable>: Decodable {
    let value: Value?

    init(from decoder: Decoder) throws { value = try? Value(from: decoder) }
}
