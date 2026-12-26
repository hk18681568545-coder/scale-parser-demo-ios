import Foundation
import CoreBluetooth
import ScaleParserSDK

/// The Demo's own CoreBluetooth layer. It scans for `IF_B7O` / `IF_B70`, connects, subscribes to
/// every notify/indicate characteristic and feeds every incoming notification into the pure
/// parsing SDK (`ScaleParser`). The SDK itself never touches Bluetooth.
final class BleScaleLink: NSObject, CBCentralManagerDelegate, CBPeripheralDelegate {

    private let model: DemoModel
    private let parser: ScaleParser
    private let t: (String, String) -> String
    private let bleQueue = DispatchQueue(label: "com.ifscale.parser.demo.ble")

    private var central: CBCentralManager!
    private var peripheral: CBPeripheral?
    private var writeChar: CBCharacteristic?

    private var wantRunning = false
    private var scanning = false
    private var discoveryStarted = false
    private var readyEmitted = false
    private var serviceCount = 0
    private var charsDone = 0
    private var totalSubs = 0
    private var subscribedOk = 0
    private var connectAttempts = 0
    private var reconFailures = 0
    private var connectTimeout: DispatchWorkItem?
    private var rxPackets = 0
    private var rxBytes = 0

    init(model: DemoModel, parser: ScaleParser) {
        self.model = model
        self.parser = parser
        self.t = { [weak model] zh, en in model?.t(zh, en) ?? zh }
        super.init()
        central = CBCentralManager(
            delegate: self,
            queue: bleQueue,
            options: [CBCentralManagerOptionShowPowerAlertKey: false]
        )
    }

    // MARK: - Public API

    func start() {
        bleQueue.async {
            self.wantRunning = true
            self.reconFailures = 0
            if self.central.state == .poweredOn {
                self.startScan()
            }
        }
    }

    func stop() {
        bleQueue.async {
            self.wantRunning = false
            self.stopScan()
            self.closePeripheral()
            self.parser.reset()
            self.emitDevice(self.t("等待搜索 IF_B7O / IF_B70", "Waiting for IF_B7O / IF_B70"), "")
            self.emit(LText("未连接", "Disconnected"),
                      LText("已停止（点「开始搜索连接」恢复）", "Stopped (tap Scan & connect to resume)"),
                      .idle)
        }
    }

    func sendAck() {
        bleQueue.async {
            guard let p = self.peripheral, let ch = self.writeChar else {
                self.log(self.t("尚未就绪，无法发送 ACK", "Not ready yet; cannot send ACK"))
                return
            }
            self.write(p, ch, ScaleProtocol.ackFrame(normal: true), tag: "ACK")
        }
    }

    /// Protocol V10 3.2.1 unit switch: b15 unit code 00=kg / 01=lb / 02=st / 03=jin, 19-byte frame.
    func syncUnitV10(_ code: UInt8, label: String) {
        bleQueue.async {
            guard let p = self.peripheral, let ch = self.writeChar else {
                self.log(self.t("尚未就绪，无法切换单位 \(label)", "Not ready yet; cannot switch unit to \(label)"))
                return
            }
            let frame = ScaleProtocol.buildFrame(
                subCode: 0x01,
                dataAfterSub: [0, 0, 0, 0, 0, 0, 0, 0, code, 0, 0]
            )
            let codeHex = String(format: "%02X", code)
            let hex = ScaleProtocol.bytesToHex(frame)
            self.log(self.t("切换单位 \(label)（3.2.1 单位码 0x\(codeHex)）：\(hex)",
                            "Switch unit to \(label) (3.2.1 unit code 0x\(codeHex)): \(hex)"))
            self.write(p, ch, frame, tag: "UNIT_SYNC")
        }
    }

    // MARK: - Scan / connect

    private func matchesName(_ name: String) -> Bool {
        let norm = name.uppercased().replacingOccurrences(of: "O", with: "0")
        return norm.contains("IF_B70")
    }

    private func startScan() {
        if !wantRunning { return }
        guard central.state == .poweredOn else { return }
        stopScan()
        scanning = true
        emit(LText("搜索中", "Scanning"),
             LText("正在搜索 IF_B7O / IF_B70（踩亮体脂秤）…", "Searching for IF_B7O / IF_B70 (wake the scale)…"),
             .scanning)
        central.scanForPeripherals(
            withServices: nil,
            options: [CBCentralManagerScanOptionAllowDuplicatesKey: false]
        )
    }

    private func stopScan() {
        if !scanning { return }
        scanning = false
        if central.state == .poweredOn {
            central.stopScan()
        }
    }

    private func attemptConnect() {
        guard let p = peripheral else { return }
        connectAttempts += 1
        let id = p.identifier.uuidString
        emit(LText("连接中", "Connecting"),
             LText("正在直连 \(id)（第 \(connectAttempts) 次）…", "Connecting to \(id) (attempt \(connectAttempts))…"),
             .connecting)
        connectTimeout?.cancel()
        let work = DispatchWorkItem { [weak self] in
            guard let self = self else { return }
            if self.peripheral?.state != .connected {
                self.log(self.t("连接超时（12s），重试", "Connect timeout (12s), retrying"))
                self.onAttemptFailed()
            }
        }
        connectTimeout = work
        bleQueue.asyncAfter(deadline: .now() + 12, execute: work)
        central.connect(p, options: nil)
    }

    private func onAttemptFailed() {
        closePeripheral()
        if connectAttempts < 2 {
            log(t("0.8s 后重试连接", "Retrying connection in 0.8s"))
            bleQueue.asyncAfter(deadline: .now() + 0.8) { [weak self] in
                self?.attemptConnect()
            }
        } else {
            let delay = min(1.5 * pow(2.0, Double(min(reconFailures, 3))), 12.0)
            reconFailures += 1
            emit(LText("搜索中", "Scanning"),
                 LText("连接未成功，\(Int(delay))s 后重新搜索…", "Connection failed, rescanning in \(Int(delay))s…"),
                 .scanning)
            bleQueue.asyncAfter(deadline: .now() + delay) { [weak self] in
                self?.startScan()
            }
        }
    }

    private func closePeripheral() {
        connectTimeout?.cancel()
        connectTimeout = nil
        if let p = peripheral {
            p.delegate = nil
            if central.state == .poweredOn {
                central.cancelPeripheralConnection(p)
            }
        }
        peripheral = nil
        writeChar = nil
        discoveryStarted = false
        readyEmitted = false
        serviceCount = 0
        charsDone = 0
        totalSubs = 0
        subscribedOk = 0
    }

    // MARK: - CBCentralManagerDelegate

    func centralManagerDidUpdateState(_ central: CBCentralManager) {
        switch central.state {
        case .poweredOn:
            emit(LText("未连接", "Disconnected"), LText("蓝牙已就绪", "Bluetooth ready"), .idle)
            if wantRunning {
                startScan()
            }
        case .poweredOff:
            emit(LText("需处理", "Action needed"), LText("请先打开手机蓝牙", "Please turn on Bluetooth first"), .error)
        case .unauthorized:
            emit(LText("无权限", "No permission"),
                 LText("请在系统设置中允许本 App 使用蓝牙", "Allow Bluetooth for this app in Settings"),
                 .error)
        case .unsupported:
            emit(LText("需处理", "Action needed"),
                 LText("本机不支持 BLE 扫描", "BLE scanning not supported on this device"),
                 .error)
        default:
            break
        }
    }

    func centralManager(_ central: CBCentralManager,
                        didDiscover peripheral: CBPeripheral,
                        advertisementData: [String: Any],
                        rssi RSSI: NSNumber) {
        let advName = (advertisementData[CBAdvertisementDataLocalNameKey] as? String) ?? peripheral.name ?? ""
        guard matchesName(advName) else { return }
        stopScan()
        self.peripheral = peripheral
        peripheral.delegate = self
        connectAttempts = 0
        emitDevice(advName, peripheral.identifier.uuidString)
        log(t("发现目标 \(advName)", "Target found: \(advName)"))
        attemptConnect()
    }

    func centralManager(_ central: CBCentralManager, didConnect peripheral: CBPeripheral) {
        connectTimeout?.cancel()
        connectTimeout = nil
        reconFailures = 0
        discoveryStarted = false
        emit(LText("已连接", "Connected"),
             LText("GATT 已连接，正在发现服务…", "GATT connected, discovering services…"),
             .connected)
        log(t("GATT 已连接", "GATT connected"))
        peripheral.discoverServices(nil)
    }

    func centralManager(_ central: CBCentralManager, didFailToConnect peripheral: CBPeripheral, error: Error?) {
        log(t("连接失败：\(error?.localizedDescription ?? "未知错误")",
              "Connect failed: \(error?.localizedDescription ?? "unknown error")"))
        onAttemptFailed()
    }

    func centralManager(_ central: CBCentralManager,
                        didDisconnectPeripheral peripheral: CBPeripheral,
                        error: Error?) {
        let wasActive = self.peripheral != nil
        closePeripheral()
        parser.reset()
        emitDevice(t("等待搜索 IF_B7O / IF_B70", "Waiting for IF_B7O / IF_B70"), "")
        emit(LText("未连接", "Disconnected"), LText("连接已断开", "Disconnected"), .idle)
        log(t("连接断开", "Disconnected"))
        if wantRunning && wasActive {
            let delay = min(1.5 * pow(2.0, Double(min(reconFailures, 3))), 12.0)
            reconFailures += 1
            bleQueue.asyncAfter(deadline: .now() + delay) { [weak self] in
                self?.startScan()
            }
        }
    }

    // MARK: - CBPeripheralDelegate

    func peripheral(_ peripheral: CBPeripheral, didDiscoverServices error: Error?) {
        if let e = error {
            log(t("服务发现失败：\(e.localizedDescription)", "Service discovery failed: \(e.localizedDescription)"))
            return
        }
        guard let services = peripheral.services else { return }
        serviceCount = services.count
        charsDone = 0
        totalSubs = 0
        subscribedOk = 0
        readyEmitted = false
        writeChar = nil
        for s in services {
            peripheral.discoverCharacteristics(nil, for: s)
        }
    }

    func peripheral(_ peripheral: CBPeripheral,
                    didDiscoverCharacteristicsFor service: CBService,
                    error: Error?) {
        if let e = error {
            log(t("特征发现失败：\(e.localizedDescription)", "Characteristic discovery failed: \(e.localizedDescription)"))
        }
        let chars = service.characteristics ?? []
        let hasNotify = chars.contains { $0.properties.contains(.notify) || $0.properties.contains(.indicate) }
        for ch in chars {
            // Skip the standard Service Changed characteristic.
            if ch.uuid == CBUUID(string: "2A05") { continue }
            if ch.properties.contains(.notify) || ch.properties.contains(.indicate) {
                peripheral.setNotifyValue(true, for: ch)
                totalSubs += 1
            }
            if ch.properties.contains(.write) || ch.properties.contains(.writeWithoutResponse) {
                if writeChar == nil || hasNotify {
                    writeChar = ch
                }
            }
        }
        charsDone += 1
        if charsDone >= serviceCount {
            finalizeSubscriptions(peripheral)
        }
    }

    private func finalizeSubscriptions(_ peripheral: CBPeripheral) {
        let writeName = writeChar?.uuid.uuidString ?? t("未找到", "not found")
        log(t("自动选定下发通道：\(writeName)", "Write channel: \(writeName)"))
        log(t("准备订阅 \(totalSubs) 个 CCCD", "Subscribing to \(totalSubs) CCCD(s)"))
        if totalSubs == 0 {
            emit(LText("需处理", "Action needed"),
                 LText("未发现可订阅的通知特征", "No subscribable notify characteristic found"),
                 .error)
            return
        }
        if subscribedOk >= totalSubs {
            emitReady()
        }
    }

    func peripheral(_ peripheral: CBPeripheral,
                    didUpdateNotificationStateFor characteristic: CBCharacteristic,
                    error: Error?) {
        if let e = error {
            log(t("CCCD 订阅回调失败：\(e.localizedDescription)",
                  "CCCD subscribe callback failed: \(e.localizedDescription)"))
        } else {
            subscribedOk += 1
        }
        if totalSubs > 0 && subscribedOk >= totalSubs && !readyEmitted {
            emitReady()
        }
    }

    private func emitReady() {
        readyEmitted = true
        emit(LText("已就绪", "Ready"),
             LText("已订阅 \(subscribedOk)/\(totalSubs) 个通知特征，请站上秤",
                   "Subscribed \(subscribedOk)/\(totalSubs) notify characteristics, step on the scale"),
             .connected)
        // Some scales start streaming 0x80 only after receiving an ACK once ready.
        bleQueue.asyncAfter(deadline: .now() + 0.3) { [weak self] in
            self?.sendAck()
        }
    }

    func peripheral(_ peripheral: CBPeripheral,
                    didUpdateValueFor characteristic: CBCharacteristic,
                    error: Error?) {
        guard let data = characteristic.value, !data.isEmpty else { return }
        rxPackets += 1
        rxBytes += data.count
        if rxPackets == 1 || rxPackets % 20 == 0 {
            log(t("已收到 \(rxPackets) 包通知 / \(rxBytes) 字节",
                  "Received \(rxPackets) notifications / \(rxBytes) bytes"))
        }
        let uuid = characteristic.uuid.uuidString
        model.appendRaw(data: data, uuid: uuid)
        // The single parsing entry point: hand the host BLE bytes to the pure parsing SDK.
        _ = parser.feed(data, characteristicUUID: uuid)
    }

    func peripheral(_ peripheral: CBPeripheral,
                    didWriteValueFor characteristic: CBCharacteristic,
                    error: Error?) {
        if let e = error {
            log(t("特征写入失败 \(characteristic.uuid.uuidString)：\(e.localizedDescription)",
                  "Characteristic write failed \(characteristic.uuid.uuidString): \(e.localizedDescription)"))
        }
    }

    // MARK: - Write

    private func write(_ p: CBPeripheral, _ ch: CBCharacteristic, _ data: Data, tag: String) {
        let type: CBCharacteristicWriteType = ch.properties.contains(.writeWithoutResponse) ? .withoutResponse : .withResponse
        p.writeValue(data, for: ch, type: type)
        log("TX \(tag) \(ScaleProtocol.bytesToHex(data))")
    }

    // MARK: - Emit helpers (always hop to the main thread)

    private func emit(_ badge: LText, _ detail: LText, _ tone: BleTone) {
        model.setState(badge, detail, tone)
    }

    private func emitDevice(_ name: String, _ id: String) {
        model.setDevice(name, id)
    }

    private func log(_ message: String) {
        model.appendLog(message)
    }
}
