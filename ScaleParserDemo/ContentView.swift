import SwiftUI

extension Color {
    init(hex: UInt32) {
        self.init(
            .sRGB,
            red: Double((hex >> 16) & 0xFF) / 255.0,
            green: Double((hex >> 8) & 0xFF) / 255.0,
            blue: Double(hex & 0xFF) / 255.0,
            opacity: 1.0
        )
    }
}

struct Card<Content: View>: View {
    let content: Content

    init(@ViewBuilder content: () -> Content) {
        self.content = content()
    }

    var body: some View {
        content
            .padding(14)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(RoundedRectangle(cornerRadius: 18).fill(Color.white))
            .shadow(color: Color.black.opacity(0.04), radius: 6, x: 0, y: 2)
    }
}

struct ContentView: View {
    @ObservedObject var model: DemoModel

    var body: some View {
        ZStack {
            Color(hex: 0xF4F6FA).edgesIgnoringSafeArea(.all)
            ScrollView {
                VStack(spacing: 14) {
                    header
                    deviceCard
                    currentUnitCard
                    weightCard
                    rawCard
                    actionRow
                    ackRow
                    unitSection
                    logCard
                }
                .padding(.horizontal, 16)
                .padding(.vertical, 12)
            }
        }
        .onAppear { model.start() }
    }

    // MARK: - Colors by tone

    private var badgeBg: UInt32 {
        switch model.tone {
        case .scanning: return 0xDBEAFE
        case .connecting: return 0xFEF3C7
        case .connected: return 0xDCFCE7
        case .error: return 0xFEE2E2
        case .idle: return 0xE5E7EB
        }
    }

    private var badgeFg: UInt32 {
        switch model.tone {
        case .scanning: return 0x1D4ED8
        case .connecting: return 0xB45309
        case .connected: return 0x16A34A
        case .error: return 0xDC2626
        case .idle: return 0x6B7280
        }
    }

    private var detailColor: UInt32 {
        switch model.tone {
        case .scanning: return 0x2563EB
        case .connecting: return 0xD97706
        case .connected: return 0x16A34A
        case .error: return 0xDC2626
        case .idle: return 0x6B7280
        }
    }

    // MARK: - Header

    private var header: some View {
        HStack(alignment: .center, spacing: 8) {
            VStack(alignment: .leading, spacing: 2) {
                Text(model.t("体脂秤解析 Demo", "Scale Parser Demo"))
                    .font(.system(size: 21, weight: .bold))
                    .foregroundColor(Color(hex: 0x111827))
                Text(model.t("宿主 BLE 连接 + IF-Scale Parser 纯解析 SDK", "Host BLE link + IF-Scale Parser SDK"))
                    .font(.system(size: 11))
                    .foregroundColor(Color(hex: 0x9CA3AF))
            }
            Spacer(minLength: 4)
            Text(model.text(model.badge))
                .font(.system(size: 12, weight: .bold))
                .foregroundColor(Color(hex: badgeFg))
                .padding(.horizontal, 12)
                .padding(.vertical, 6)
                .background(Capsule().fill(Color(hex: badgeBg)))
            Button(action: { model.toggleLanguage() }) {
                Text(model.t("EN", "中文"))
                    .font(.system(size: 12, weight: .bold))
                    .foregroundColor(Color(hex: 0x374151))
                    .padding(.horizontal, 10)
                    .padding(.vertical, 7)
                    .background(RoundedRectangle(cornerRadius: 12).fill(Color.white))
                    .overlay(RoundedRectangle(cornerRadius: 12).stroke(Color(hex: 0xE5E7EB), lineWidth: 1))
            }
        }
    }

    // MARK: - Device card

    private var deviceCard: some View {
        Card {
            VStack(alignment: .leading, spacing: 4) {
                Text(model.deviceName.isEmpty
                        ? model.t("等待搜索 IF_B7O / IF_B70", "Waiting for IF_B7O / IF_B70")
                        : model.deviceName)
                    .font(.system(size: 15, weight: .bold))
                    .foregroundColor(Color(hex: 0x111827))
                if !model.deviceId.isEmpty {
                    Text(model.deviceId)
                        .font(.system(size: 12))
                        .foregroundColor(Color(hex: 0x9CA3AF))
                }
                Text(model.text(model.detail))
                    .font(.system(size: 12))
                    .foregroundColor(Color(hex: detailColor))
                    .padding(.top, 2)
            }
        }
    }

    // MARK: - Current scale unit card (reported unit from frame)

    private var currentUnitCard: some View {
        Card {
            VStack(spacing: 6) {
                HStack {
                    Text(model.t("当前单位重量（秤上报）", "Current scale unit (reported)"))
                        .font(.system(size: 14, weight: .bold))
                        .foregroundColor(Color(hex: 0x374151))
                    Spacer()
                    Text(model.currentUnitCodeText)
                        .font(.system(size: 12, weight: .bold, design: .monospaced))
                        .foregroundColor(Color(hex: 0x2563EB))
                }

                Text(model.text(model.weightState))
                    .font(.system(size: 13))
                    .foregroundColor(Color(hex: model.weightColor))
                    .frame(maxWidth: .infinity)
                    .padding(.top, 2)

                HStack(alignment: .firstTextBaseline, spacing: 8) {
                    Text(model.currentUnitValueText)
                        .font(.system(size: 64, weight: .bold))
                        .foregroundColor(Color(hex: 0x2563EB))
                        .lineLimit(1)
                        .minimumScaleFactor(0.5)
                    Text(model.currentUnitLabelText)
                        .font(.system(size: 26, weight: .bold))
                        .foregroundColor(Color(hex: 0x2563EB))
                }
                .frame(maxWidth: .infinity, alignment: .center)

                Text(model.text(model.currentUnitMeta))
                    .font(.system(size: 12))
                    .foregroundColor(Color(hex: 0x6B7280))
                    .frame(maxWidth: .infinity)
                    .multilineTextAlignment(.center)
            }
        }
    }

    // MARK: - Weight reference card (compact kg / lb side by side)

    private var weightCard: some View {
        Card {
            VStack(spacing: 6) {
                Text(model.t("KG / LB 参考对照", "KG / LB reference"))
                    .font(.system(size: 11, weight: .bold))
                    .foregroundColor(Color(hex: 0x9CA3AF))
                    .frame(maxWidth: .infinity)

                HStack(alignment: .center, spacing: 0) {
                    VStack(spacing: 2) {
                        Text("KILOGRAMS")
                            .font(.system(size: 10, weight: .bold))
                            .foregroundColor(Color(hex: 0x9CA3AF))
                        Text(model.kgText)
                            .font(.system(size: 28, weight: .bold))
                            .foregroundColor(Color(hex: 0x111827))
                            .lineLimit(1)
                            .minimumScaleFactor(0.5)
                        Text("kg")
                            .font(.system(size: 12, weight: .bold))
                            .foregroundColor(Color(hex: 0x2563EB))
                    }
                    .frame(maxWidth: .infinity)

                    Rectangle()
                        .fill(Color(hex: 0xE5E7EB))
                        .frame(width: 1, height: 58)

                    VStack(spacing: 2) {
                        Text("POUNDS")
                            .font(.system(size: 10, weight: .bold))
                            .foregroundColor(Color(hex: 0x9CA3AF))
                        Text(model.lbText)
                            .font(.system(size: 28, weight: .bold))
                            .foregroundColor(Color(hex: 0x111827))
                            .lineLimit(1)
                            .minimumScaleFactor(0.5)
                        Text("lb")
                            .font(.system(size: 12, weight: .bold))
                            .foregroundColor(Color(hex: 0x16A34A))
                    }
                    .frame(maxWidth: .infinity)
                }
                .padding(.top, 4)
            }
        }
    }

    // MARK: - Serial raw window

    private var rawCard: some View {
        Card {
            VStack(alignment: .leading, spacing: 10) {
                HStack {
                    Text(model.t("串口数据（实时原始帧）", "Serial data (live raw frames)"))
                        .font(.system(size: 13, weight: .bold))
                        .foregroundColor(Color(hex: 0x374151))
                    Spacer()
                    Text(model.printEnabled ? model.t("打印中 ●", "Printing ●") : model.t("未开启", "Off"))
                        .font(.system(size: 11))
                        .foregroundColor(Color(hex: model.printEnabled ? 0x16A34A : 0x9CA3AF))
                }

                HStack(spacing: 10) {
                    printButton(model.t("启动打印", "Start printing"), active: model.printEnabled, isStart: true) {
                        model.printEnabled = true
                    }
                    printButton(model.t("停止打印", "Stop printing"), active: !model.printEnabled, isStart: false) {
                        model.printEnabled = false
                    }
                }

                ScrollViewReader { proxy in
                    ScrollView {
                        VStack(alignment: .leading, spacing: 3) {
                            if model.rawLines.isEmpty {
                                Text(model.t("点击「启动打印」后，这里实时显示收到的原始 BLE 串口数据（十六进制）",
                                             "Tap Start printing to show the raw BLE notifications (hex) here in real time"))
                                    .font(.system(size: 11, design: .monospaced))
                                    .foregroundColor(Color(hex: 0xA7F3D0))
                            }
                            ForEach(model.rawLines.indices, id: \.self) { idx in
                                Text(model.rawLines[idx])
                                    .font(.system(size: 11, design: .monospaced))
                                    .foregroundColor(Color(hex: 0xA7F3D0))
                                    .id(idx)
                            }
                        }
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .padding(10)
                    }
                    .frame(height: 150)
                    .background(RoundedRectangle(cornerRadius: 10).fill(Color(hex: 0x111827)))
                    .onChange(of: model.rawLines.count) { count in
                        if count > 0 {
                            proxy.scrollTo(count - 1, anchor: .bottom)
                        }
                    }
                }
            }
        }
    }

    private func printButton(_ title: String, active: Bool, isStart: Bool, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Text(title)
                .font(.system(size: 13, weight: .semibold))
                .foregroundColor(Color(hex: active ? 0xFFFFFF : (isStart ? 0x374151 : 0xDC2626)))
                .frame(maxWidth: .infinity)
                .frame(height: 40)
                .background(
                    RoundedRectangle(cornerRadius: 10)
                        .fill(Color(hex: active ? (isStart ? 0x2563EB : 0xFEE2E2) : 0xFFFFFF))
                )
                .overlay(
                    RoundedRectangle(cornerRadius: 10)
                        .stroke(Color(hex: 0xE5E7EB), lineWidth: active ? 0 : 1)
                )
        }
    }

    // MARK: - Action buttons

    private var actionRow: some View {
        HStack(spacing: 10) {
            Button(action: { model.link.start() }) {
                Text(model.t("开始搜索连接", "Scan & connect"))
                    .font(.system(size: 14, weight: .semibold))
                    .foregroundColor(.white)
                    .frame(maxWidth: .infinity)
                    .frame(height: 48)
                    .background(RoundedRectangle(cornerRadius: 12).fill(Color(hex: 0x2563EB)))
            }
            Button(action: { model.stop() }) {
                Text(model.t("断开", "Disconnect"))
                    .font(.system(size: 14, weight: .semibold))
                    .foregroundColor(Color(hex: 0x374151))
                    .frame(maxWidth: .infinity)
                    .frame(height: 48)
                    .background(RoundedRectangle(cornerRadius: 12).fill(Color.white))
                    .overlay(RoundedRectangle(cornerRadius: 12).stroke(Color(hex: 0xE5E7EB), lineWidth: 1))
            }
        }
    }

    private var ackRow: some View {
        Button(action: { model.link.sendAck() }) {
            Text(model.t("发送 ACK（正常接收 00）", "Send ACK (normal receive 00)"))
                .font(.system(size: 13, weight: .semibold))
                .foregroundColor(Color(hex: 0x374151))
                .frame(maxWidth: .infinity)
                .frame(height: 44)
                .background(RoundedRectangle(cornerRadius: 12).fill(Color.white))
                .overlay(RoundedRectangle(cornerRadius: 12).stroke(Color(hex: 0xE5E7EB), lineWidth: 1))
        }
    }

    // MARK: - Unit switch (protocol V10 3.2.1)

    private var unitSection: some View {
        VStack(alignment: .leading, spacing: 6) {
            Text(model.t("切换秤体单位（3.2.1 单位同步）", "Switch scale unit (3.2.1 unit sync)"))
                .font(.system(size: 12, weight: .bold))
                .foregroundColor(Color(hex: 0x6B7280))
            HStack(spacing: 8) {
                unitButton("kg (00)", code: 0x00, label: "kg")
                unitButton("lb (01)", code: 0x01, label: "lb")
            }
            HStack(spacing: 8) {
                unitButton("st (02)", code: 0x02, label: "st")
                unitButton(model.t("斤 (03)", "jin (03)"), code: 0x03, label: model.t("斤", "jin"))
            }
        }
    }

    private func unitButton(_ title: String, code: UInt8, label: String) -> some View {
        Button(action: { model.link.syncUnitV10(code, label: label) }) {
            Text(title)
                .font(.system(size: 13, weight: .medium))
                .foregroundColor(Color(hex: 0x374151))
                .frame(maxWidth: .infinity)
                .frame(height: 42)
                .background(RoundedRectangle(cornerRadius: 10).fill(Color.white))
                .overlay(RoundedRectangle(cornerRadius: 10).stroke(Color(hex: 0xE5E7EB), lineWidth: 1))
        }
    }

    // MARK: - Parse log

    private var logCard: some View {
        Card {
            VStack(alignment: .leading, spacing: 8) {
                Text(model.t("解析日志（最近帧）", "Parse log (recent frames)"))
                    .font(.system(size: 13, weight: .bold))
                    .foregroundColor(Color(hex: 0x374151))
                Text(model.logs.isEmpty
                        ? model.t("等待数据…", "Waiting for data…")
                        : model.logs.joined(separator: "\n"))
                    .font(.system(size: 11))
                    .foregroundColor(Color(hex: 0x6B7280))
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
    }
}
