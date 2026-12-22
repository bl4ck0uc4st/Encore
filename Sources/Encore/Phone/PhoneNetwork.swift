import Darwin
import Foundation
import Network
import SystemConfiguration

/// Finds the address a phone can reach this Mac at, and tells neighbours from strangers.
enum PhoneNetwork {
    /// One of the Mac's connections.
    struct Interface: Equatable {
        enum Kind: Int { case wifi, ethernet, other }
        var name: String
        var kind: Kind
        var address: String
    }

    // MARK: Neighbours

    /// True for addresses that only exist inside a home or office network, or on this Mac.
    static func isNearby(_ host: NWEndpoint.Host) -> Bool {
        switch host {
        case .ipv4(let address):
            return isPrivate([UInt8](address.rawValue))
        case .ipv6(let address):
            let bytes = [UInt8](address.rawValue)
            guard bytes.count == 16 else { return false }
            // An older address in newer clothes.
            if bytes[0..<10].allSatisfy({ $0 == 0 }), bytes[10] == 255, bytes[11] == 255 { return isPrivate(Array(bytes[12...])) }
            if bytes[0..<15].allSatisfy({ $0 == 0 }), bytes[15] == 1 { return true }
            return (bytes[0] == 0xFE && bytes[1] & 0xC0 == 0x80) || bytes[0] & 0xFE == 0xFC
        default:
            return false
        }
    }

    static func isPrivate(_ parts: [UInt8]) -> Bool {
        guard parts.count == 4 else { return false }
        switch (parts[0], parts[1]) {
        case (10, _), (127, _), (192, 168), (169, 254): return true
        case (172, 16...31): return true
        default: return false
        }
    }

    // MARK: This Mac

    /// Phones are on Wi-Fi, so that comes first, then a cable, then anything else that fits. An address
    /// a Mac gave itself because nobody else did comes last.
    static func best(_ interfaces: [Interface]) -> String? {
        func rank(_ interface: Interface) -> Int { interface.kind.rawValue + (interface.address.hasPrefix("169.254.") ? 10 : 0) }
        let usable = interfaces.filter { interface in
            let parts = interface.address.split(separator: ".").compactMap { UInt8($0) }
            return isPrivate(parts) && parts[0] != 127
        }
        return usable.min { rank($0) < rank($1) }?.address
    }

    /// Every connection with an older kind of address. Tunnels, such as a VPN, lead somewhere else.
    static func interfaces(on path: NWPath?) -> [Interface] {
        var kinds: [String: Interface.Kind] = [:]
        for interface in path?.availableInterfaces ?? [] {
            switch interface.type {
            case .wifi: kinds[interface.name] = .wifi
            case .wiredEthernet: kinds[interface.name] = .ethernet
            default: kinds[interface.name] = .other
            }
        }
        var list: UnsafeMutablePointer<ifaddrs>?
        guard getifaddrs(&list) == 0, let first = list else { return [] }
        defer { freeifaddrs(first) }
        var found: [Interface] = []
        for item in sequence(first: first, next: { $0.pointee.ifa_next }) {
            let flags = Int32(bitPattern: item.pointee.ifa_flags)
            guard flags & IFF_UP != 0, flags & IFF_RUNNING != 0, flags & IFF_LOOPBACK == 0, flags & IFF_POINTOPOINT == 0,
                  let address = item.pointee.ifa_addr, Int32(address.pointee.sa_family) == AF_INET else { continue }
            var text = [CChar](repeating: 0, count: Int(NI_MAXHOST))
            guard getnameinfo(address, socklen_t(address.pointee.sa_len), &text, socklen_t(text.count), nil, 0, NI_NUMERICHOST) == 0 else { continue }
            let name = String(cString: item.pointee.ifa_name)
            found.append(Interface(name: name, kind: kinds[name] ?? .other, address: String(cString: text)))
        }
        return found
    }

    /// The name other devices on the network find this Mac by, such as "Studio-Mac.local".
    static var localName: String? {
        guard let name = SCDynamicStoreCopyLocalHostName(nil) as String?, !name.isEmpty else { return nil }
        return name + ".local"
    }

    /// The name people gave this Mac.
    static var computerName: String? {
        guard let name = SCDynamicStoreCopyComputerName(nil, nil) as String?, !name.isEmpty else { return nil }
        return name
    }
}
