import Foundation

/// Body-fat scale protocol (major function code 0x03) parser and frame builder.
/// Pure Foundation with no CoreBluetooth / platform dependency.
///
/// Frame layout:
///   `10 00 00 C5` (4B preamble) | length (1B, total frame bytes) | major code `03` |
///   sub-function code (1B, b[6]) | payload | checksum (1B)
/// Checksum = sum(b[4] .. b[n-2]) & 0xFF
public enum ScaleProtocol {

    private static let divLabel = ["100g", "50g", "10g", "200g"]

    public static func bytesToHex(_ data: Data) -> String {
        data.map { String(format: "%02X", $0) }.joined(separator: " ")
    }

    public static func hexToBytes(_ s: String) -> Data? {
        let cleaned = s.replacingOccurrences(of: "0x", with: " ")
            .replacingOccurrences(of: ",", with: " ")
        let tokens = cleaned.split(whereSeparator: { $0.isWhitespace })
        var out: [UInt8] = []
        for t in tokens {
            guard let v = UInt8(t, radix: 16) else { return nil }
            out.append(v)
        }
        return Data(out)
    }

    public static func fromHex(_ hex: String) -> Data? {
        hexToBytes(hex)
    }

    public static func verifyChecksum(_ data: Data) -> Bool {
        let b = [UInt8](data)
        if b.count < 6 { return false }
        let sum = b[4..<(b.count - 1)].reduce(0) { ($0 + Int($1)) & 0xFF }
        return sum == Int(b[b.count - 1])
    }

    /// Parse one complete frame. Never crashes on short or malformed input.
    public static func parseFrame(
        _ data: Data,
        characteristicUUID: String = "",
        timestamp: Date = Date()
    ) -> ScaleFrame {
        let b = [UInt8](data)
        let n = b.count
        let declared = n > 4 ? Int(b[4]) : 0
        // b[5] is always 0x03; the real sub-function code lives at b[6].
        let sub = n > 6 ? Int(b[6]) : -1
        let type = ScaleFrameType.fromSubCode(sub)

        let checksumOk = verifyChecksum(data)
        let lengthOk = declared == n && n >= 8

        var fields: [ScaleField] = []
        var kg: Double?
        var lb: Double?
        var isStable: Bool?
        var unit: ScaleUnit?
        var division: Int?
        var divisionLabel: String?
        var responseCode: Int?
        var operationStatus: Int?
        var timeDiffSeconds: UInt32?
        var overload = false

        switch type {
        case .liveWeight where n >= 14:
            let kgRaw = Int(b[7]) << 8 | Int(b[8])
            let lbRaw = Int(b[9]) << 8 | Int(b[10])
            let ub = Int(b[11])
            let div = (ub >> 4) & 0x0F
            let uCode = ub & 0x0F
            let divisor: Double = (div == 1 || div == 2) ? 100.0 : 10.0
            overload = (kgRaw == 0xFFFF || lbRaw == 0xFFFF)
            kg = Double(kgRaw) / divisor
            lb = Double(lbRaw) / divisor
            let flag = b[12]
            isStable = (flag == 0xAA)
            unit = ScaleUnit.fromCode(uCode)
            division = div
            divisionLabel = div < divLabel.count ? divLabel[div] : nil
            let stabilityText = flag == 0xAA ? "stable" :
                (flag == 0xA0 ? "unstable / measuring" : String(format: "unknown (0x%02X)", flag))
            fields.append(ScaleField(label: "Weight (kg)", value: String(format: "%.2f kg", kg!)))
            fields.append(ScaleField(label: "Weight (LB)", value: String(format: "%.2f LB", lb!)))
            fields.append(ScaleField(label: "Unit / division", value: "\(unit?.label ?? "?") · \(divisionLabel ?? "?")"))
            fields.append(ScaleField(label: "Stability", value: stabilityText))
            if overload {
                fields.append(ScaleField(label: "Notice", value: "live weight FFFF (overload or no valid measurement)"))
            }

        case .ack where n >= 9:
            let rc = Int(b[7])
            responseCode = rc
            let txt = rc == 0x00 ? "normal receive (00)" :
                (rc == 0x0A ? "request interrupt (0A)" : String(format: "response 0x%02X", rc))
            fields.append(ScaleField(label: "Ack result", value: txt))

        case .unitSync where n >= 16:
            let ub = Int(b[15])
            unit = ScaleUnit.fromCode(ub & 0x0F)
            fields.append(ScaleField(label: "Unit byte", value: String(format: "0x%02X (%@)", ub, unit?.label ?? "?")))
            fields.append(ScaleField(label: "Flags / sequence", value: "\(b[7]) / \(b[8])"))

        case .syncConfirm where n >= 8:
            let st = Int(b[7])
            operationStatus = st
            fields.append(ScaleField(label: "Sync status", value: st == 0x01 ? "success / request sync (01)" : String(format: "0x%02X", st)))

        // 真机 IF_B7O 实测 0x82 为 31B（长度 0x1F，b28=X1, b29=预留, b30=校验）；协议表上限 32B，故门槛放至 30B
        case .finalResult where n >= 30:
            let wRaw = Int(b[10]) << 8 | Int(b[11])
            kg = Double(wRaw) * 0.1
            lb = kg! * 2.20462
            overload = (wRaw == 0xFFFF)
            let t = UInt32(b[24]) << 24 | UInt32(b[25]) << 16 | UInt32(b[26]) << 8 | UInt32(b[27])
            timeDiffSeconds = t
            if n > 28 {
                let x1 = Int(b[28])
                division = (x1 >> 4) & 0x0F
                unit = ScaleUnit.fromCode(x1 & 0x0F)
                divisionLabel = division! < divLabel.count ? divLabel[division!] : nil
            }
            fields.append(ScaleField(label: "Final weight", value: String(format: "%.1f kg", kg!)))
            fields.append(ScaleField(label: "Pounds", value: String(format: "%.2f LB", lb!)))
            if overload {
                fields.append(ScaleField(label: "Notice", value: "raw weight FFFF (overload or no valid measurement)"))
            }
            fields.append(ScaleField(label: "Time difference", value: "\(t) s"))
            if n > 28 {
                fields.append(ScaleField(label: "Unit / division (X1)",
                                         value: "\(unit?.label ?? "?") · \(divisionLabel ?? "?") (0x\(String(format: "%02X", Int(b[28]))))"))
            }

        default:
            fields.append(ScaleField(
                label: "Note",
                value: String(format: "unrecognized sub-code 0x%02X or frame too short (%d B)", max(0, sub), n)
            ))
        }

        return ScaleFrame(
            type: type,
            subCode: sub,
            length: n,
            declaredLength: declared,
            checksumOk: checksumOk,
            lengthOk: lengthOk,
            valid: checksumOk && lengthOk,
            kg: kg,
            lb: lb,
            isStable: isStable,
            unit: unit,
            division: division,
            divisionLabel: divisionLabel,
            responseCode: responseCode,
            operationStatus: operationStatus,
            timeDiffSeconds: timeDiffSeconds,
            overload: overload,
            fields: fields,
            hex: bytesToHex(data),
            characteristicUUID: characteristicUUID,
            timestamp: timestamp
        )
    }

    /// Build a raw frame with the proper 0x03 major code, length and checksum.
    public static func buildFrame(subCode: Int, dataAfterSub: [UInt8]) -> Data {
        let totalLen = dataAfterSub.count + 8
        precondition(totalLen >= 8 && totalLen <= 255, "Frame length out of range: \(totalLen)")
        var arr: [UInt8] = [0x10, 0x00, 0x00, 0xC5, UInt8(totalLen), 0x03, UInt8(subCode & 0xFF)]
        arr.append(contentsOf: dataAfterSub)
        let sum = arr[4...].reduce(0) { ($0 + Int($1)) & 0xFF }
        arr.append(UInt8(sum))
        return Data(arr)
    }

    /// Receive acknowledgement: normal=true -> `10 00 00 C5 09 03 00 00 0C`; false -> interrupt (0A).
    public static func ackFrame(normal: Bool = true) -> Data {
        buildFrame(subCode: 0x00, dataAfterSub: [normal ? 0x00 : 0x0A])
    }

    /// Unit sync frame (0x01, 19 bytes). Returns raw bytes; the host App sends them over its own BLE channel.
    public static func unitSyncFrame(_ unit: ScaleUnit) -> Data {
        buildFrame(subCode: 0x01, dataAfterSub: [0, 0, 0, 0, 0, 0, 0, 0, unit.rawValue, 0, 0])
    }
}
