import Foundation

/// Display unit carried by the scale protocol (0x80 b[11] low nibble / 0x01 b[15]).
public enum ScaleUnit: UInt8 {
    case kg = 1
    case lb = 2
    case st = 3
    case jin = 4

    public var label: String {
        switch self {
        case .kg: return "kg"
        case .lb: return "LB"
        case .st: return "ST"
        case .jin: return "jin"
        }
    }

    public static func fromCode(_ code: Int) -> ScaleUnit? {
        ScaleUnit(rawValue: UInt8(code))
    }
}

/// Sub-function code (b[6]) category of a complete frame.
public enum ScaleFrameType: Int {
    case ack = 0x00
    case unitSync = 0x01
    case liveWeight = 0x80
    case syncConfirm = 0x81
    case finalResult = 0x82
    case unknown = -1

    public static func fromSubCode(_ subCode: Int) -> ScaleFrameType {
        ScaleFrameType(rawValue: subCode) ?? .unknown
    }
}

/// Human-readable key/value pair for debug panels and logs.
public struct ScaleField {
    public let label: String
    public let value: String

    public init(label: String, value: String) {
        self.label = label
        self.value = value
    }
}

/// Strongly typed result of one parsed frame.
///
/// `valid` is true only when the declared length matches the actual length and the checksum passes.
/// Invalid frames are still returned so the host App can log or diagnose corrupted data.
public struct ScaleFrame {
    public let type: ScaleFrameType
    public let subCode: Int
    public let length: Int
    public let declaredLength: Int
    public let checksumOk: Bool
    public let lengthOk: Bool
    public let valid: Bool
    public let kg: Double?
    public let lb: Double?
    public let isStable: Bool?
    public let unit: ScaleUnit?
    public let division: Int?
    public let divisionLabel: String?
    public let responseCode: Int?
    public let operationStatus: Int?
    public let timeDiffSeconds: UInt32?
    public let overload: Bool
    public let fields: [ScaleField]
    public let hex: String
    public let characteristicUUID: String
    public let timestamp: Date

    public init(
        type: ScaleFrameType,
        subCode: Int,
        length: Int,
        declaredLength: Int,
        checksumOk: Bool,
        lengthOk: Bool,
        valid: Bool,
        kg: Double? = nil,
        lb: Double? = nil,
        isStable: Bool? = nil,
        unit: ScaleUnit? = nil,
        division: Int? = nil,
        divisionLabel: String? = nil,
        responseCode: Int? = nil,
        operationStatus: Int? = nil,
        timeDiffSeconds: UInt32? = nil,
        overload: Bool = false,
        fields: [ScaleField] = [],
        hex: String = "",
        characteristicUUID: String = "",
        timestamp: Date = Date()
    ) {
        self.type = type
        self.subCode = subCode
        self.length = length
        self.declaredLength = declaredLength
        self.checksumOk = checksumOk
        self.lengthOk = lengthOk
        self.valid = valid
        self.kg = kg
        self.lb = lb
        self.isStable = isStable
        self.unit = unit
        self.division = division
        self.divisionLabel = divisionLabel
        self.responseCode = responseCode
        self.operationStatus = operationStatus
        self.timeDiffSeconds = timeDiffSeconds
        self.overload = overload
        self.fields = fields
        self.hex = hex
        self.characteristicUUID = characteristicUUID
        self.timestamp = timestamp
    }
}
