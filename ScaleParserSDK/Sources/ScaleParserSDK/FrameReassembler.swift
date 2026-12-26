import Foundation

/// Streaming BLE packet reassembler (one instance per notification characteristic).
///
/// With the default ATT MTU of 23 bytes a 32-byte final-result frame (0x82) is split into
/// 20 + 12 byte notifications. This class buffers incoming bytes until the declared frame
/// length is reached, handles garbage before the preamble, and caps its internal buffer so
/// malformed streams can never grow without bound.
public final class FrameReassembler {
    private var buf: [UInt8] = []
    private let maxBufferBytes: Int
    private let pre: [UInt8] = [0x10, 0x00, 0x00, 0xC5]

    public init(maxBufferBytes: Int = 512) {
        self.maxBufferBytes = max(128, maxBufferBytes)
    }

    public func reset() {
        buf.removeAll(keepingCapacity: true)
    }

    public func bufferedByteCount() -> Int {
        buf.count
    }

    public func feed(_ data: Data) -> [Data] {
        buf.append(contentsOf: data)
        if buf.count > maxBufferBytes {
            buf.removeFirst(buf.count - maxBufferBytes)
        }
        var out: [Data] = []
        while buf.count >= 5 {
            let pos = findPreamble()
            if pos < 0 {
                // Keep at most the last 3 bytes if they could be a partial preamble (starting with 0x10).
                var keep = 0
                for k in max(0, buf.count - 3)..<buf.count {
                    if buf[k] == 0x10 {
                        keep = buf.count - k
                        break
                    }
                }
                if keep < buf.count {
                    buf.removeFirst(buf.count - keep)
                }
                break
            }
            if pos > 0 {
                buf.removeFirst(pos)
            }
            if buf.count < 5 { break }
            let declared = Int(buf[4])
            if declared < 8 || declared > 128 {
                buf.removeFirst()
                continue
            }
            if buf.count >= declared {
                out.append(Data(buf[0..<declared]))
                buf.removeFirst(declared)
            } else {
                break
            }
        }
        return out
    }

    private func findPreamble() -> Int {
        let limit = buf.count - 4
        if limit < 0 { return -1 }
        for j in 0...limit {
            if buf[j] == pre[0] && buf[j + 1] == pre[1] &&
               buf[j + 2] == pre[2] && buf[j + 3] == pre[3] {
                return j
            }
        }
        return -1
    }
}
