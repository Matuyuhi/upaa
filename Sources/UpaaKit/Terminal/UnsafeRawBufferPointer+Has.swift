import Foundation

extension UnsafeRawBufferPointer {
    /// Whether the bytes are somewhere in it, one after another.
    func has(_ bytes: [UInt8]) -> Bool {
        guard let baseAddress else { return bytes.isEmpty }
        return memmem(baseAddress, count, bytes, bytes.count) != nil
    }
}
