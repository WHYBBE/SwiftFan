import SwiftUI

struct CurveEditorView: View {
    @ObservedObject var controller: FanController
    @State private var editingCurve: FanCurve
    @State private var selectedPointID: UUID?
    @State private var showHighRPMAlert = false
    @State private var highRPMAlertMessage = ""
    /// 同一编辑会话内只弹一次，避免拖动时反复打断
    @State private var didAlertHighRPMThisSession = false

    init(controller: FanController) {
        self.controller = controller
        _editingCurve = State(initialValue: controller.activeCurve)
    }

    private var fanMinRPM: Double {
        controller.fans.map(\.minRPM).min() ?? 1000
    }

    private var fanMaxRPM: Double {
        controller.fans.map(\.maxRPM).max() ?? 6000
    }

    private var highRPMPoints: [(percent: Double, rpm: Double)] {
        let threshold = FanInfo.highRPMWarningThreshold
        return editingCurve.points.compactMap { point in
            let rpm = FanInfo.rpm(fromPercent: point.rpmPercent, min: fanMinRPM, max: fanMaxRPM)
            return rpm > threshold ? (point.rpmPercent, rpm) : nil
        }
    }

    private var maxCurveRPM: Double {
        editingCurve.points
            .map { FanInfo.rpm(fromPercent: $0.rpmPercent, min: fanMinRPM, max: fanMaxRPM) }
            .max() ?? 0
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            HStack {
                Text("风扇曲线")
                    .font(.headline)
                Spacer()
                Picker("曲线", selection: Binding(
                    get: { controller.selectedCurveID ?? controller.curves.first?.id },
                    set: { id in
                        if let id, let curve = controller.curves.first(where: { $0.id == id }) {
                            controller.selectCurve(curve)
                            editingCurve = curve
                            didAlertHighRPMThisSession = false
                        }
                    }
                )) {
                    ForEach(controller.curves) { curve in
                        Text(curve.name).tag(Optional(curve.id))
                    }
                }
                .labelsHidden()
                .frame(width: 140)

                Button {
                    controller.addCurve()
                    editingCurve = controller.activeCurve
                    didAlertHighRPMThisSession = false
                } label: {
                    Image(systemName: "plus")
                }
                .help("新建曲线")

                Button(role: .destructive) {
                    controller.deleteCurve(editingCurve)
                    editingCurve = controller.activeCurve
                    didAlertHighRPMThisSession = false
                } label: {
                    Image(systemName: "trash")
                }
                .disabled(controller.curves.count <= 1)
                .help("删除曲线")
            }

            TextField("曲线名称", text: $editingCurve.name)
                .textFieldStyle(.roundedBorder)
                .onChange(of: editingCurve.name) { _ in
                    controller.updateCurve(editingCurve)
                }

            if !highRPMPoints.isEmpty {
                highRPMWarningBanner
            }

            CurveCanvas(
                points: $editingCurve.points,
                selectedPointID: $selectedPointID,
                currentTemp: controller.primaryTemperature,
                currentPercent: controller.appliedPercent,
                highRPMThresholdPercent: highRPMThresholdPercent,
                fanMinRPM: fanMinRPM,
                fanMaxRPM: fanMaxRPM
            )
            .frame(height: 220)
            .background(Color(nsColor: .controlBackgroundColor))
            .clipShape(RoundedRectangle(cornerRadius: 10))
            .overlay(
                RoundedRectangle(cornerRadius: 10)
                    .stroke(
                        highRPMPoints.isEmpty ? Color.secondary.opacity(0.2) : Color.orange.opacity(0.6),
                        lineWidth: highRPMPoints.isEmpty ? 1 : 1.5
                    )
            )
            .onChange(of: editingCurve.points) { _ in
                editingCurve.normalize()
                controller.updateCurve(editingCurve)
                evaluateHighRPMWarning()
            }

            if let id = selectedPointID,
               let index = editingCurve.points.firstIndex(where: { $0.id == id }) {
                let pointRPM = FanInfo.rpm(
                    fromPercent: editingCurve.points[index].rpmPercent,
                    min: fanMinRPM,
                    max: fanMaxRPM
                )
                HStack(spacing: 16) {
                    VStack(alignment: .leading) {
                        Text("温度 °C")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                        Slider(
                            value: Binding(
                                get: { editingCurve.points[index].temperature },
                                set: { editingCurve.points[index].temperature = $0 }
                            ),
                            in: 30...100,
                            step: 1
                        )
                        Text("\(Int(editingCurve.points[index].temperature))°C")
                            .monospacedDigit()
                    }

                    VStack(alignment: .leading) {
                        Text("转速 %")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                        Slider(
                            value: Binding(
                                get: { editingCurve.points[index].rpmPercent },
                                set: { editingCurve.points[index].rpmPercent = $0 }
                            ),
                            in: 0...100,
                            step: 1
                        )
                        HStack(spacing: 6) {
                            Text("\(Int(editingCurve.points[index].rpmPercent))%")
                                .monospacedDigit()
                            Text("≈ \(Int(pointRPM)) RPM")
                                .font(.caption)
                                .monospacedDigit()
                                .foregroundStyle(pointRPM > FanInfo.highRPMWarningThreshold ? .orange : .secondary)
                        }
                    }

                    Button("删除点") {
                        guard editingCurve.points.count > 2 else { return }
                        editingCurve.points.removeAll { $0.id == id }
                        selectedPointID = nil
                        controller.updateCurve(editingCurve)
                    }
                    .disabled(editingCurve.points.count <= 2)
                }
            } else {
                Text("点击曲线上的点进行编辑，或双击空白处添加点。转速超过 \(Int(FanInfo.highRPMWarningThreshold)) RPM 会提示。")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }

            HStack {
                Button("添加点") {
                    let temp = (editingCurve.points.map(\.temperature).max() ?? 70) + 5
                    let percent = editingCurve.rpmPercent(for: temp)
                    let point = CurvePoint(temperature: min(100, temp), rpmPercent: percent)
                    editingCurve.points.append(point)
                    editingCurve.normalize()
                    selectedPointID = point.id
                    controller.updateCurve(editingCurve)
                }

                Spacer()

                if let temp = controller.primaryTemperature {
                    let p = editingCurve.rpmPercent(for: temp)
                    let rpm = FanInfo.rpm(fromPercent: p, min: fanMinRPM, max: fanMaxRPM)
                    Text("当前 \(String(format: "%.1f", temp))°C → \(Int(p))% (≈\(Int(rpm)) RPM)")
                        .font(.callout.monospacedDigit())
                        .foregroundStyle(rpm > FanInfo.highRPMWarningThreshold ? .orange : .secondary)
                }
            }
        }
        .onChange(of: controller.selectedCurveID) { _ in
            editingCurve = controller.activeCurve
            didAlertHighRPMThisSession = false
        }
        .onAppear {
            evaluateHighRPMWarning()
        }
        .alert("高转速警告", isPresented: $showHighRPMAlert) {
            Button("知道了", role: .cancel) {}
        } message: {
            Text(highRPMAlertMessage)
        }
    }

    private var highRPMThresholdPercent: Double {
        let span = fanMaxRPM - fanMinRPM
        guard span > 0 else { return 100 }
        let p = (FanInfo.highRPMWarningThreshold - fanMinRPM) / span * 100
        return min(100, max(0, p))
    }

    private var highRPMWarningBanner: some View {
        HStack(alignment: .top, spacing: 10) {
            Image(systemName: "exclamationmark.triangle.fill")
                .foregroundStyle(.orange)
            VStack(alignment: .leading, spacing: 4) {
                Text("曲线含超过 \(Int(FanInfo.highRPMWarningThreshold)) RPM 的点")
                    .font(.callout.weight(.semibold))
                Text("最高约 \(Int(maxCurveRPM)) RPM。长时间高转速会增加噪音、功耗与风扇磨损，请确认有必要再使用。")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
            Spacer(minLength: 0)
        }
        .padding(10)
        .background(Color.orange.opacity(0.12))
        .clipShape(RoundedRectangle(cornerRadius: 8))
    }

    private func evaluateHighRPMWarning() {
        guard let peak = highRPMPoints.max(by: { $0.rpm < $1.rpm }) else { return }
        guard !didAlertHighRPMThisSession else { return }
        didAlertHighRPMThisSession = true
        highRPMAlertMessage = """
        当前曲线中有控制点对应约 \(Int(peak.rpm)) RPM（\(Int(peak.percent))%），已超过 \(Int(FanInfo.highRPMWarningThreshold)) RPM。

        持续高转速可能加速风扇磨损并产生较大噪音。建议仅在高温负载时短暂使用，或将曲线点调低。
        """
        showHighRPMAlert = true
    }
}

// MARK: - Canvas

struct CurveCanvas: View {
    @Binding var points: [CurvePoint]
    @Binding var selectedPointID: UUID?
    var currentTemp: Double?
    var currentPercent: Double?
    var highRPMThresholdPercent: Double = 100
    var fanMinRPM: Double = 1000
    var fanMaxRPM: Double = 6000

    private let tempRange: ClosedRange<Double> = 30...100
    private let rpmRange: ClosedRange<Double> = 0...100

    var body: some View {
        GeometryReader { geo in
            let size = geo.size
            ZStack {
                grid(in: size)
                highRPMZone(in: size)

                // 曲线路径
                Path { path in
                    let sorted = points.sorted { $0.temperature < $1.temperature }
                    guard let first = sorted.first else { return }
                    path.move(to: position(for: first, in: size))
                    for point in sorted.dropFirst() {
                        path.addLine(to: position(for: point, in: size))
                    }
                }
                .stroke(Color.accentColor, style: StrokeStyle(lineWidth: 2.5, lineCap: .round, lineJoin: .round))

                // 当前运行点
                if let temp = currentTemp, let percent = currentPercent {
                    let p = position(temp: temp, percent: percent, in: size)
                    Circle()
                        .fill(Color.orange)
                        .frame(width: 10, height: 10)
                        .position(p)
                        .shadow(color: .orange.opacity(0.5), radius: 4)
                }

                // 控制点
                ForEach(points) { point in
                    let pos = position(for: point, in: size)
                    let rpm = FanInfo.rpm(fromPercent: point.rpmPercent, min: fanMinRPM, max: fanMaxRPM)
                    let isHigh = rpm > FanInfo.highRPMWarningThreshold
                    Circle()
                        .fill(
                            selectedPointID == point.id
                                ? (isHigh ? Color.orange : Color.accentColor)
                                : (isHigh ? Color.orange : Color.primary)
                        )
                        .frame(width: selectedPointID == point.id ? 12 : 9, height: selectedPointID == point.id ? 12 : 9)
                        .overlay(
                            Circle().stroke(Color(nsColor: .windowBackgroundColor), lineWidth: 2)
                        )
                        .position(pos)
                        .gesture(
                            DragGesture()
                                .onChanged { value in
                                    selectedPointID = point.id
                                    if let index = points.firstIndex(where: { $0.id == point.id }) {
                                        points[index].temperature = temperature(for: value.location, in: size)
                                        points[index].rpmPercent = percent(for: value.location, in: size)
                                    }
                                }
                        )
                        .onTapGesture {
                            selectedPointID = point.id
                        }
                }
            }
            .contentShape(Rectangle())
            .onTapGesture(count: 2) { location in
                let point = CurvePoint(
                    temperature: temperature(for: location, in: size),
                    rpmPercent: percent(for: location, in: size)
                )
                points.append(point)
                selectedPointID = point.id
            }
            .padding(8)
        }
    }

    private func highRPMZone(in size: CGSize) -> some View {
        let threshold = min(100, max(0, highRPMThresholdPercent))
        guard threshold < 100 else { return AnyView(EmptyView()) }
        let y = size.height - CGFloat(threshold / 100) * size.height
        return AnyView(
            ZStack(alignment: .topLeading) {
                Rectangle()
                    .fill(Color.orange.opacity(0.08))
                    .frame(height: max(0, y))
                Path { path in
                    path.move(to: CGPoint(x: 0, y: y))
                    path.addLine(to: CGPoint(x: size.width, y: y))
                }
                .stroke(Color.orange.opacity(0.45), style: StrokeStyle(lineWidth: 1, dash: [4, 3]))
                Text("\(Int(FanInfo.highRPMWarningThreshold))+ RPM")
                    .font(.caption2)
                    .foregroundStyle(.orange)
                    .padding(.leading, 6)
                    .padding(.top, 2)
                    .offset(y: max(0, y - 16))
            }
        )
    }

    private func grid(in size: CGSize) -> some View {
        ZStack {
            Path { path in
                for i in 0...7 {
                    let x = size.width * CGFloat(i) / 7
                    path.move(to: CGPoint(x: x, y: 0))
                    path.addLine(to: CGPoint(x: x, y: size.height))
                }
                for i in 0...5 {
                    let y = size.height * CGFloat(i) / 5
                    path.move(to: CGPoint(x: 0, y: y))
                    path.addLine(to: CGPoint(x: size.width, y: y))
                }
            }
            .stroke(Color.secondary.opacity(0.12), lineWidth: 1)

            VStack {
                HStack {
                    Text("100%")
                    Spacer()
                    Text("30°C")
                }
                Spacer()
                HStack {
                    Text("0%")
                    Spacer()
                    Text("100°C")
                }
            }
            .font(.caption2)
            .foregroundStyle(.secondary)
            .padding(6)
        }
    }

    private func position(for point: CurvePoint, in size: CGSize) -> CGPoint {
        position(temp: point.temperature, percent: point.rpmPercent, in: size)
    }

    private func position(temp: Double, percent: Double, in size: CGSize) -> CGPoint {
        let x = CGFloat((temp - tempRange.lowerBound) / (tempRange.upperBound - tempRange.lowerBound)) * size.width
        let y = size.height - CGFloat((percent - rpmRange.lowerBound) / (rpmRange.upperBound - rpmRange.lowerBound)) * size.height
        return CGPoint(x: x, y: y)
    }

    private func temperature(for point: CGPoint, in size: CGSize) -> Double {
        let t = Double(point.x / max(size.width, 1)) * (tempRange.upperBound - tempRange.lowerBound) + tempRange.lowerBound
        return min(tempRange.upperBound, max(tempRange.lowerBound, t))
    }

    private func percent(for point: CGPoint, in size: CGSize) -> Double {
        let p = (1 - Double(point.y / max(size.height, 1))) * (rpmRange.upperBound - rpmRange.lowerBound) + rpmRange.lowerBound
        return min(rpmRange.upperBound, max(rpmRange.lowerBound, p))
    }
}
