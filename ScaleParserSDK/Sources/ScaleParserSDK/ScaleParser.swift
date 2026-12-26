import Foundation

/// Main entry point of the IF-Scale Parser SDK (iOS / macOS).
///
/// This class does NOT scan, connect, subscribe or write Bluetooth. Feed it raw characteristic
/// `Data` coming from your own CoreBluetooth stack (or any other BLE library, log replay, etc.)
/// and it reassembles split packets and returns strongly typed `ScaleFrame` values.
///
/// Thread safety: `feed` / `parseFrame` / `reset` are protected by an NSLock. Listener callbacks
/// are invoked on the calling thread (no dispatch queue switching is performed).
public final class ScaleParser {
    public weak var listener: ScaleParseListener?

    private let lock = NSLock()
    private var streams: [String: FrameReassembler] = [:]
    private let defaultStream = FrameReassembler()

    public init(listener: ScaleParseListener? = nil) {
        self.listener = listener
    }

    /// Feed raw notification bytes. Pass `characteristicUUID` when notifications may arrive from
    /// more than one characteristic so each stream gets its own reassembly buffer.
    public func feed(_ data: Data, characteristicUUID: String? = nil) -> [ScaleFrame] {
        var frames: [ScaleFrame] = []
        lock.lock()
        let stream: FrameReassembler
        if let uuid = characteristicUUID {
            if let existing = streams[uuid] {
                stream = existing
            } else {
                let created = FrameReassembler()
                streams[uuid] = created
                stream = created
            }
        } else {
            stream = defaultStream
        }
        frames = stream.feed(data).map {
            ScaleProtocol.parseFrame($0, characteristicUUID: characteristicUUID ?? "")
        }
        lock.unlock()
        dispatch(frames)
        return frames
    }

    /// Convenience overload for hex strings such as `"10 00 00 C5 0E 03 80 ..."`.
    @discardableResult
    public func feedHex(_ hex: String, characteristicUUID: String? = nil) -> [ScaleFrame] {
        guard let data = ScaleProtocol.hexToBytes(hex) else { return [] }
        return feed(data, characteristicUUID: characteristicUUID)
    }

    /// Parse one already-complete frame without touching any reassembly buffer.
    @discardableResult
    public func parseFrame(_ data: Data, characteristicUUID: String = "") -> ScaleFrame {
        let parsed = ScaleProtocol.parseFrame(data, characteristicUUID: characteristicUUID)
        dispatch([parsed])
        return parsed
    }

    /// Clear all reassembly buffers.
    public func reset() {
        lock.lock()
        defaultStream.reset()
        streams.values.forEach { $0.reset() }
        streams.removeAll()
        lock.unlock()
    }

    /// Clear the reassembly buffer of one characteristic.
    public func reset(_ characteristicUUID: String) {
        lock.lock()
        streams.removeValue(forKey: characteristicUUID)?.reset()
        lock.unlock()
    }

    /// Number of incomplete bytes currently buffered.
    public func bufferedByteCount(_ characteristicUUID: String? = nil) -> Int {
        lock.lock()
        defer { lock.unlock() }
        if let uuid = characteristicUUID {
            return streams[uuid]?.bufferedByteCount() ?? 0
        }
        return defaultStream.bufferedByteCount() + streams.values.reduce(0) { $0 + $1.bufferedByteCount() }
    }

    private func dispatch(_ frames: [ScaleFrame]) {
        guard let l = listener else { return }
        for f in frames {
            l.scaleParser(self, didParse: f)
            if !f.valid {
                l.scaleParser(self, didReceiveInvalidFrame: f)
                continue
            }
            if f.type == .liveWeight, let kg = f.kg, let lb = f.lb, let stable = f.isStable {
                l.scaleParser(self, didReceiveLiveWeight: f, kg: kg, lb: lb, stable: stable)
            } else if f.type == .finalResult, let kg = f.kg, let lb = f.lb, !f.overload {
                l.scaleParser(self, didReceiveMeasurement: f, kg: kg, lb: lb)
            }
        }
    }
}
