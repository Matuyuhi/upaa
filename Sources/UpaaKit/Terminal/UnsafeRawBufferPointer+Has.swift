import Foundation

extension UnsafeRawBufferPointer {
    /// Whether the bytes are somewhere in it, one after another.
    func has(_ bytes: [UInt8]) -> Bool {
        end(of: bytes) != nil
    }

    /// Where the bytes end, at the first place that has them.
    func end(of bytes: [UInt8]) -> Int? {
        guard let baseAddress else { return bytes.isEmpty ? 0 : nil }
        return memmem(baseAddress, count, bytes, bytes.count).map { UnsafeRawPointer($0) - baseAddress + bytes.count }
    }
}
