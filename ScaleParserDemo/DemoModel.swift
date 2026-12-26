import Foundation
import Combine
import ScaleParserSDK

/// A string pair used for every UI label so switching the in-app language re-renders immediately.
struct LText {
    let zh: String
    let en: String
    init(_ zh: String, _ en: String) {
        self.zh = zh
        self.en = en
    }
}

enum BleTone {
    case idle, scanning, connecting, connected, error
}

/// View model of the Demo. Owns the pure parsing SDK (`ScaleParser`), receives raw BLE bytes from
/// `BleScaleLink` (the Demo's own CoreBluetooth layer) and exposes display state to SwiftUI.
final class DemoModel: ObservableObject, ScaleParseListener {

    // MARK: - Published UI state

    @Published var lang: String
    @Published var badge: LText = LText("未连接", "Disconnected")
    @Published var detail: LText = LText("正在初始化…", "Initializing…")
    @Published var tone: BleTone = .idle
    @Published var deviceName: String = ""
    @Published var deviceId: String = ""
    @Published var weightState: LText = LText("踩亮体脂秤并站上去", "Step on the scale to wake it up")
    @Published var weightColor: UInt32 = 0x6B7280
    @Published var kgText: String = "--.--"
    @Published var lbText: String = "--.--"
    @Published var currentUnitValueText: String = "--.--"
    @Published var currentUnitLabelText: String = "kg"
    @Published var currentUnitCodeText: String = "0x01"
    @Published var currentUnitMeta: LText = LText("等待秤上报当前单位（01=kg，02=lb，03=st，04=斤）",
                                                  "Waiting for reported unit (01=kg, 02=lb, 03=st, 04=jin)")
    @Published var rawLines: [String] = []
    @Published var logs: [String] = []
    @Published var printEnabled: Bool = true

    // MARK: - Core objects

    let parser: ScaleParser
    private(set) lazy var link: BleScaleLink = BleScaleLink(model: self, parser: self.parser)
    private var started = false
    private var lastReportedUnit: ScaleUnit = .kg

    private let timeFmt: DateFormatter = {
        let f = DateFormatter()
        f.locale = Locale(identifier: "en_US_POSIX")
        f.dateFormat = "HH:mm:ss.SSS"
        return f
    }()

    init() {
        let saved = UserDefaults.standard.string(forKey: "lang")
        let sysZh = (Locale.current.languageCode ?? "zh").hasPrefix("zh")
        lang = saved ?? (sysZh ? "zh" : "en")
        parser = ScaleParser()
        parser.listener = self
    }

    // MARK: - Localization

    func t(_ zh: String, _ en: String) -> String { lang == "en" ? en : zh }

    func text(_ s: LText) -> String { lang == "en" ? s.en : s.zh }

    func toggleLanguage() {
        lang = (lang == "en") ? "zh" : "en"
        UserDefaults.standard.set(lang, forKey: "lang")
    }

    // MARK: - Lifecycle

    func start() {
        if started { return }
        started = true
        link.start()
    }

    func stop() {
        link.stop()
    }

    // MARK: - Callbacks from BleScaleLink (may arrive on the BLE queue)

    func setState(_ badge: LText, _ detail: LText, _ tone: BleTone) {
        DispatchQueue.main.async {
            self.badge = badge
            self.detail = detail
            self.tone = tone
        }
    }

    func setDevice(_ name: String, _ id: String) {
        DispatchQueue.main.async {
            self.deviceName = name
            self.deviceId = id
        }
    }

    func appendLog(_ message: String) {
        DispatchQueue.main.async {
            self.logs.insert(message, at: 0)
            if self.logs.count > 8 {
                self.logs.removeLast(self.logs.count - 8)
            }
        }
    }

    func appendRaw(data: Data, uuid: String) {
        DispatchQueue.main.async {
            guard self.printEnabled else { return }
            let ts = self.timeFmt.string(from: Date())
            let short = String(uuid.suffix(4)).uppercased()
            let line = "\(ts) RX(\(data.count)B) [\(short)] \(ScaleProtocol.bytesToHex(data))"
            self.rawLines.append(line)
            if self.rawLines.count > 200 {
                self.rawLines.removeFirst(self.rawLines.count - 200)
            }
        }
    }

    // MARK: - ScaleParseListener (pure parsing SDK callbacks)

    func scaleParser(_ parser: ScaleParser, didParse frame: ScaleFrame) {
        if let u = frame.unit { lastReportedUnit = u }
        if frame.overload {
            DispatchQueue.main.async {
                self.weightState = LText("超载 / 无效测量", "Overload / invalid")
                self.weightColor = 0xDC2626
                self.applyCurrentOverload()
            }
            let code = String(format: "%02X", frame.subCode)
            appendLog(t("超载帧（FFFF） 0x\(code)", "Overload frame (FFFF) 0x\(code)"))
            return
        }
        if frame.valid && frame.type != .liveWeight && frame.type != .finalResult {
            let code = String(format: "%02X", frame.subCode)
            appendLog("frame \(frame.type) 0x\(code) valid=true")
        }
    }

    func scaleParser(_ parser: ScaleParser, didReceiveLiveWeight frame: ScaleFrame, kg: Double, lb: Double, stable: Bool) {
        let unit = frame.unit ?? lastReportedUnit
        lastReportedUnit = unit
        let kgS = String(format: "%.2f", kg)
        let lbS = String(format: "%.2f", lb)
        if frame.overload {
            DispatchQueue.main.async {
                self.weightState = LText("超载 / 无效测量", "Overload / invalid")
                self.weightColor = 0xDC2626
                self.applyCurrentOverload()
            }
            appendLog("0x80 overload unit=\(unit.label)")
            return
        }
        let curVal = currentUnitValue(kg: kg, lb: lb, unit: unit)
        let curLabel = unitDisplayLabel(unit)
        let codeStr = String(format: "0x%02X", unit.rawValue)
        var metaStr = "单位码 \(codeStr)（\(unit.label)）"
        var metaEn = "Unit code \(codeStr) (\(unit.label))"
        if let div = frame.divisionLabel, !div.isEmpty {
            metaStr += " · \(div)"
            metaEn += " · \(div)"
        }
        DispatchQueue.main.async {
            self.kgText = kgS
            self.lbText = lbS
            self.currentUnitValueText = curVal
            self.currentUnitLabelText = curLabel
            self.currentUnitCodeText = codeStr
            self.currentUnitMeta = LText(metaStr, metaEn)
            self.weightState = stable
                ? LText("稳定 · 实时体重", "Stable · live weight")
                : LText("测量中…", "Measuring…")
            self.weightColor = stable ? 0x16A34A : 0x2563EB
        }
        appendLog(String(format: "0x80 live  %.2f kg / %.2f lb", kg, lb) + "  unit=\(unit.label) stable=\(stable)")
    }

    func scaleParser(_ parser: ScaleParser, didReceiveMeasurement frame: ScaleFrame, kg: Double, lb: Double) {
        let unit = frame.unit ?? lastReportedUnit
        lastReportedUnit = unit
        let kgS = String(format: "%.2f", kg)
        let lbS = String(format: "%.2f", lb)
        let curVal = currentUnitValue(kg: kg, lb: lb, unit: unit)
        let curLabel = unitDisplayLabel(unit)
        let codeStr = String(format: "0x%02X", unit.rawValue)
        var metaStr = "单位码 \(codeStr)（\(unit.label)）"
        var metaEn = "Unit code \(codeStr) (\(unit.label))"
        if let div = frame.divisionLabel, !div.isEmpty {
            metaStr += " · \(div)"
            metaEn += " · \(div)"
        }
        DispatchQueue.main.async {
            self.kgText = kgS
            self.lbText = lbS
            self.currentUnitValueText = curVal
            self.currentUnitLabelText = curLabel
            self.currentUnitCodeText = codeStr
            self.currentUnitMeta = LText(metaStr, metaEn)
            self.weightState = LText("最终结果", "Final result")
            self.weightColor = 0x16A34A
        }
        appendLog(String(format: "0x82 final %.1f kg / %.2f lb", kg, lb) + "  unit=\(unit.label)")
    }

    func scaleParser(_ parser: ScaleParser, didReceiveInvalidFrame frame: ScaleFrame) {
        appendLog(t("坏帧校验失败 checksumOk=\(frame.checksumOk) lengthOk=\(frame.lengthOk)",
                    "Bad frame: checksumOk=\(frame.checksumOk) lengthOk=\(frame.lengthOk)"))
    }

    /// 按秤上报的当前单位换算主显示值（KG/LB 直接取值，ST 由 kg 换算，JIN = kg*2）
    private func currentUnitValue(kg: Double, lb: Double, unit: ScaleUnit) -> String {
        switch unit {
        case .kg: return String(format: "%.2f", kg)
        case .lb: return String(format: "%.2f", lb)
        case .st: return String(format: "%.2f", kg * 2.20462262 / 14.0)
        case .jin: return String(format: "%.2f", kg * 2.0)
        }
    }

    private func unitDisplayLabel(_ unit: ScaleUnit) -> String {
        switch unit {
        case .kg: return "kg"
        case .lb: return "lb"
        case .st: return "st"
        case .jin: return t("斤", "jin")
        }
    }

    /// Must be called on the main thread.
    private func applyCurrentOverload() {
        let unit = lastReportedUnit
        currentUnitValueText = "----"
        currentUnitLabelText = unitDisplayLabel(unit)
        currentUnitCodeText = String(format: "0x%02X", unit.rawValue)
        currentUnitMeta = LText("超载 / 无效测量", "Overload / invalid")
    }
}
