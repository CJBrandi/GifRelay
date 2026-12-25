import Foundation

// TCP messages consist of a four-byte network-order length followed by the payload.
enum SyncFrame {
    static func encode(_ payload: Data) -> Data {
        var length = UInt32(payload.count).bigEndian
        return Data(bytes: &length, count: 4) + payload
    }

    static func length(_ header: Data, limit: Int) -> Int? {
        guard header.count == 4 else { return nil }
        let size = header.reduce(0) { ($0 << 8) | Int($1) }
        return (1...limit).contains(size) ? size : nil
    }
}
