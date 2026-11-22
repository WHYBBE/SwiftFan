import SwiftUI

struct CurveEditorView: View {
    @ObservedObject var controller: FanController
    @State private var editingCurve: FanCurve
    @State private var selectedPointID: UUID?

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
        VStack(alignment: .leading, spacing: 12) {
            // 工具栏：名称 + 选择 + 操作（去掉重复标题行）
            HStack(spacing: 10) {
                TextField("曲线名称", text: $editingCurve.name)
                    .textFieldStyle(.roundedBorder)
                    .frame(maxWidth: 220)
                    .onChange(of: editingCurve.name) { _, _ in
                        commitEditingCurve(normalize: false)
                    }

                Picker("曲线", selection: Binding(
                    get: { controller.selectedCurveID ?? controller.curves.first?.id },
                    set: { id in
                        if let id, let curve = controller.curves.first(where: { $0.id == id }) {
                            controller.selectCurve(curve)
                            editingCurve = curve
                            selectedPointID = nil
                        }
                    }
                )) {
                    ForEach(controller.curves) { curve in
                        Text(curve.name).tag(Optional(curve.id))
                    }
                }
                .labelsHidden()
                .frame(width: 130)

                Spacer(minLength: 8)

                Button {
                    controller.addCurve()
                    editingCurve = controller.activeCurve
                    selectedPointID = nil
                } label: {
                    Label("新建", systemImage: "plus")
                }
                .help("新建曲线")

                Button(role: .destructive) {
                    controller.deleteCurve(editingCurve)
                    editingCurve = controller.activeCurve
                    selectedPointID = nil
                } label: {
                    Label("删除", systemImage: "trash")
                }
                .disabled(controller.curves.count <= 1)
                .help("删除当前曲线")
            }

            // 高转速 hint：图表外，不遮挡曲线
            if !highRPMPoints.isEmpty {
                HStack(spacing: 6) {
                    Image(systemName: "exclamationmark.triangle.fill")
                        .font(.caption)
                    Text(String(format: String(localized: "曲线含超过 %lld RPM 的点 · 最高约 %lld RPM，长时间高转速会增加磨损与噪音"),
                                Int(FanInfo.highRPMWarningThreshold),
                                Int(maxCurveRPM)))
                        .font(.caption)
                        .lineLimit(2)
                    Spacer(minLength: 0)
                }
                .foregroundStyle(.orange)
                .padding(.horizontal, 10)
                .padding(.vertical, 6)
                .background(Color.orange.opacity(0.1))
                .clipShape(RoundedRectangle(cornerRadius: 8, style: .continuous))
            }

            CurveCanvas(
                points: $editingCurve.points,
                selectedPointID: $selectedPointID,
                currentTemp: controller.primaryTemperature,
                currentPercent: controller.appliedPercent,
                highRPMThresholdPercent: highRPMThresholdPercent,
                fanMinRPM: fanMinRPM,
                fanMaxRPM: fanMaxRPM,
                onPointsChanged: { commitEditingCurve(normalize: false) },
                onEditEnded: { commitEditingCurve(normalize: true) }
            )
            .frame(minHeight: 250)
            .frame(maxWidth: .infinity)
            .background(Color(nsColor: .controlBackgroundColor))
            .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
            .overlay(
                RoundedRectangle(cornerRadius: 10, style: .continuous)
                    .stroke(Color.primary.opacity(0.08), lineWidth: 1)
            )

            // 控制点编辑（下拉选点 + 滑条）
            pointEditorPanel

            HStack {
                Button {
                    addControlPoint()
                } label: {
                    Label("添加点", systemImage: "plus.circle")
                }

                Spacer()

                if let temp = controller.primaryTemperature {
                    let p = editingCurve.rpmPercent(for: temp)
                    let rpm = FanInfo.rpm(fromPercent: p, min: fanMinRPM, max: fanMaxRPM)
                    Text(String(format: String(localized: "当前 %.1f°C → %lld%% (≈%lld RPM)"),
                                temp, Int(p), Int(rpm)))
                        .font(.callout.monospacedDigit())
                        .foregroundStyle(rpm > FanInfo.highRPMWarningThreshold ? .orange : .secondary)
                }
            }
        }
        .onAppear {
            ensureSelectedPoint()
        }
        .onChange(of: controller.selectedCurveID) { _, _ in
            editingCurve = controller.activeCurve
            selectedPointID = nil
            ensureSelectedPoint()
        }
        .onChange(of: editingCurve.points.count) { _, _ in
            ensureSelectedPoint()
        }
        .onDisappear {
            commitEditingCurve(normalize: true)
        }
    }

    /// 按温度排序后的控制点（下拉列表用）
    private var sortedPoints: [CurvePoint] {
        editingCurve.points.sorted { $0.temperature < $1.temperature }
    }

    private var pointEditorPanel: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 10) {
                Text("编辑控制点")
                    .font(.subheadline.weight(.semibold))

                Picker("控制点", selection: Binding(
                    get: {
                        // 若当前选中无效，回退到第一个
                        if let id = selectedPointID,
                           editingCurve.points.contains(where: { $0.id == id }) {
                            return id
                        }
                        return sortedPoints.first?.id
                    },
                    set: { selectedPointID = $0 }
                )) {
                    ForEach(Array(sortedPoints.enumerated()), id: \.element.id) { offset, point in
                        let rpm = FanInfo.rpm(fromPercent: point.rpmPercent, min: fanMinRPM, max: fanMaxRPM)
                        Text(String(format: String(localized: "点 %d · %.0f°C · %d%% · ≈%d RPM"),
                                    offset + 1,
                                    point.temperature,
                                    Int(point.rpmPercent),
                                    Int(rpm)))
                            .tag(Optional(point.id))
                    }
                }
                .labelsHidden()
                .frame(maxWidth: 280)

                Spacer(minLength: 8)

                if let id = selectedPointID,
                   let index = editingCurve.points.firstIndex(where: { $0.id == id }) {
                    let pointRPM = FanInfo.rpm(
                        fromPercent: editingCurve.points[index].rpmPercent,
                        min: fanMinRPM,
                        max: fanMaxRPM
                    )
                    Text(String(format: "%.0f°C · %d%% · ≈%d RPM",
                                editingCurve.points[index].temperature,
                                Int(editingCurve.points[index].rpmPercent),
                                Int(pointRPM)))
                        .font(.caption.monospacedDigit())
                        .foregroundStyle(pointRPM > FanInfo.highRPMWarningThreshold ? .orange : .secondary)
                }
            }

            if let id = selectedPointID,
               let index = editingCurve.points.firstIndex(where: { $0.id == id }) {
                HStack(spacing: 16) {
                    VStack(alignment: .leading, spacing: 4) {
                        HStack {
                            Text("温度")
                                .font(.caption)
                                .foregroundStyle(.secondary)
                            Spacer()
                            Text("\(Int(editingCurve.points[index].temperature))°C")
                                .font(.caption.monospacedDigit())
                                .foregroundStyle(.secondary)
                        }
                        Slider(
                            value: Binding(
                                get: { editingCurve.points[index].temperature },
                                set: {
                                    editingCurve.points[index].temperature = $0
                                    commitEditingCurve(normalize: false)
                                }
                            ),
                            in: 30...100,
                            step: 1
                        )
                    }

                    VStack(alignment: .leading, spacing: 4) {
                        HStack {
                            Text("转速 %")
                                .font(.caption)
                                .foregroundStyle(.secondary)
                            Spacer()
                            let rpm = FanInfo.rpm(
                                fromPercent: editingCurve.points[index].rpmPercent,
                                min: fanMinRPM,
                                max: fanMaxRPM
                            )
                            Text("\(Int(editingCurve.points[index].rpmPercent))% · \(Int(rpm)) RPM")
                                .font(.caption.monospacedDigit())
                                .foregroundStyle(rpm > FanInfo.highRPMWarningThreshold ? .orange : .secondary)
                        }
                        Slider(
                            value: Binding(
                                get: { editingCurve.points[index].rpmPercent },
                                set: {
                                    editingCurve.points[index].rpmPercent = $0
                                    commitEditingCurve(normalize: false)
                                }
                            ),
                            in: 0...100,
                            step: 1
                        )
                    }

                    Button("删除点", role: .destructive) {
                        deleteSelectedPoint()
                    }
                    .disabled(editingCurve.points.count <= 2)
                }
            } else {
                Text("暂无控制点，请点击「添加点」")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
        }
        .padding(10)
        .background(Color(nsColor: .controlBackgroundColor))
        .clipShape(RoundedRectangle(cornerRadius: 8, style: .continuous))
    }

    private func ensureSelectedPoint() {
        if let id = selectedPointID,
           editingCurve.points.contains(where: { $0.id == id }) {
            return
        }
        selectedPointID = sortedPoints.first?.id
    }

    private func addControlPoint() {
        let temp = min(100, (editingCurve.points.map(\.temperature).max() ?? 70) + 5)
        let percent = editingCurve.rpmPercent(for: temp)
        let point = CurvePoint(temperature: temp, rpmPercent: percent)
        editingCurve.points.append(point)
        selectedPointID = point.id
        commitEditingCurve(normalize: true)
    }

    private func deleteSelectedPoint() {
        guard editingCurve.points.count > 2,
              let id = selectedPointID else { return }
        let sorted = sortedPoints
        let removedIndex = sorted.firstIndex(where: { $0.id == id })
        editingCurve.points.removeAll { $0.id == id }
        // 删除后选中相邻点
        let remaining = editingCurve.points.sorted { $0.temperature < $1.temperature }
        if let removedIndex, !remaining.isEmpty {
            let next = min(removedIndex, remaining.count - 1)
            selectedPointID = remaining[next].id
        } else {
            selectedPointID = remaining.first?.id
        }
        commitEditingCurve(normalize: true)
    }

    /// 将本地 editingCurve 写回 controller 并持久化
    private func commitEditingCurve(normalize: Bool) {
        if normalize {
            editingCurve.normalize()
            controller.updateCurve(editingCurve)
            controller.flushSettings()
        } else {
            controller.updateCurve(editingCurve)
        }
    }

    private var highRPMThresholdPercent: Double {
        let span = fanMaxRPM - fanMinRPM
        guard span > 0 else { return 100 }
        let p = (FanInfo.highRPMWarningThreshold - fanMinRPM) / span * 100
        return min(100, max(0, p))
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
    var onPointsChanged: (() -> Void)?
    var onEditEnded: (() -> Void)?

    private let tempRange: ClosedRange<Double> = 30...100
    private let rpmRange: ClosedRange<Double> = 0...100
    /// 左侧给 Y 刻度，顶部给轴标题，底部给 X 刻度，避免标签重叠
    private let plotInset = EdgeInsets(top: 28, leading: 52, bottom: 38, trailing: 14)
    private let yTicks: [Double] = [0, 25, 50, 75, 100]
    private let xTicks: [Double] = [30, 40, 50, 60, 70, 80, 90, 100]

    var body: some View {
        GeometryReader { geo in
            let size = geo.size
            let plot = plotRect(in: size)

            ZStack(alignment: .topLeading) {
                // 底：网格 + 轴线 + 刻度
                chartChrome(in: size, plot: plot)
                highRPMZone(in: plot)

                Path { path in
                    let sorted = points.sorted { $0.temperature < $1.temperature }
                    guard let first = sorted.first else { return }
                    path.move(to: position(for: first, in: plot))
                    for point in sorted.dropFirst() {
                        path.addLine(to: position(for: point, in: plot))
                    }
                }
                .stroke(Color.accentColor, style: StrokeStyle(lineWidth: 2.5, lineCap: .round, lineJoin: .round))

                if let temp = currentTemp, let percent = currentPercent {
                    let clampedTemp = min(tempRange.upperBound, max(tempRange.lowerBound, temp))
                    let clampedPercent = min(rpmRange.upperBound, max(rpmRange.lowerBound, percent))
                    let p = position(temp: clampedTemp, percent: clampedPercent, in: plot)
                    Circle()
                        .fill(Color.orange)
                        .frame(width: 10, height: 10)
                        .overlay(Circle().stroke(Color(nsColor: .controlBackgroundColor), lineWidth: 1.5))
                        .position(p)
                }

                ForEach(points) { point in
                    let pos = position(for: point, in: plot)
                    let rpm = FanInfo.rpm(fromPercent: point.rpmPercent, min: fanMinRPM, max: fanMaxRPM)
                    let isHigh = rpm > FanInfo.highRPMWarningThreshold
                    Circle()
                        .fill(
                            selectedPointID == point.id
                                ? (isHigh ? Color.orange : Color.accentColor)
                                : (isHigh ? Color.orange : Color.primary.opacity(0.85))
                        )
                        .frame(width: selectedPointID == point.id ? 12 : 9, height: selectedPointID == point.id ? 12 : 9)
                        .overlay(
                            Circle().stroke(Color(nsColor: .controlBackgroundColor), lineWidth: 2)
                        )
                        .position(pos)
                        .gesture(
                            DragGesture()
                                .onChanged { value in
                                    selectedPointID = point.id
                                    if let index = points.firstIndex(where: { $0.id == point.id }) {
                                        points[index].temperature = temperature(for: value.location, in: plot)
                                        points[index].rpmPercent = percent(for: value.location, in: plot)
                                        onPointsChanged?()
                                    }
                                }
                                .onEnded { _ in
                                    onEditEnded?()
                                }
                        )
                        .onTapGesture {
                            selectedPointID = point.id
                        }
                }
            }
            .contentShape(Rectangle())
            .onTapGesture(count: 2) { location in
                guard plot.contains(location) else { return }
                let point = CurvePoint(
                    temperature: temperature(for: location, in: plot),
                    rpmPercent: percent(for: location, in: plot)
                )
                points.append(point)
                selectedPointID = point.id
                onEditEnded?()
            }
        }
    }

    private func plotRect(in size: CGSize) -> CGRect {
        CGRect(
            x: plotInset.leading,
            y: plotInset.top,
            width: max(1, size.width - plotInset.leading - plotInset.trailing),
            height: max(1, size.height - plotInset.top - plotInset.bottom)
        )
    }

    private func chartChrome(in size: CGSize, plot: CGRect) -> some View {
        ZStack(alignment: .topLeading) {
            // 次网格（每 10°C / 12.5% 弱线）
            Path { path in
                for t in stride(from: 30.0, through: 100.0, by: 10.0) {
                    let x = xPos(temp: t, in: plot)
                    path.move(to: CGPoint(x: x, y: plot.minY))
                    path.addLine(to: CGPoint(x: x, y: plot.maxY))
                }
                for p in stride(from: 0.0, through: 100.0, by: 12.5) {
                    let y = yPos(percent: p, in: plot)
                    path.move(to: CGPoint(x: plot.minX, y: y))
                    path.addLine(to: CGPoint(x: plot.maxX, y: y))
                }
            }
            .stroke(Color.primary.opacity(0.04), lineWidth: 1)

            // 主网格（与刻度对齐）
            Path { path in
                for t in xTicks where t != 30 && t != 100 {
                    let x = xPos(temp: t, in: plot)
                    path.move(to: CGPoint(x: x, y: plot.minY))
                    path.addLine(to: CGPoint(x: x, y: plot.maxY))
                }
                for p in yTicks where p != 0 && p != 100 {
                    let y = yPos(percent: p, in: plot)
                    path.move(to: CGPoint(x: plot.minX, y: y))
                    path.addLine(to: CGPoint(x: plot.maxX, y: y))
                }
            }
            .stroke(Color.primary.opacity(0.08), lineWidth: 1)

            // 坐标轴线
            Path { path in
                path.move(to: CGPoint(x: plot.minX, y: plot.minY))
                path.addLine(to: CGPoint(x: plot.minX, y: plot.maxY))
                path.addLine(to: CGPoint(x: plot.maxX, y: plot.maxY))
            }
            .stroke(Color.primary.opacity(0.22), lineWidth: 1)

            // 刻度短线
            Path { path in
                for p in yTicks {
                    let y = yPos(percent: p, in: plot)
                    path.move(to: CGPoint(x: plot.minX - 4, y: y))
                    path.addLine(to: CGPoint(x: plot.minX, y: y))
                }
                for t in xTicks {
                    let x = xPos(temp: t, in: plot)
                    path.move(to: CGPoint(x: x, y: plot.maxY))
                    path.addLine(to: CGPoint(x: x, y: plot.maxY + 4))
                }
            }
            .stroke(Color.primary.opacity(0.28), lineWidth: 1)

            // Y 轴刻度标签（右对齐，贴轴线；100% 略下移避免与轴标题重叠）
            ForEach(yTicks, id: \.self) { p in
                let y = yPos(percent: p, in: plot)
                let labelY = p == 100 ? y + 7 : (p == 0 ? y - 6 : y)
                Text("\(Int(p))%")
                    .font(.system(size: 10, weight: .medium, design: .monospaced))
                    .foregroundStyle(.secondary)
                    .frame(width: 40, alignment: .trailing)
                    .position(x: plot.minX - 26, y: labelY)
            }

            // X 轴刻度标签
            ForEach(xTicks, id: \.self) { t in
                let x = xPos(temp: t, in: plot)
                Text("\(Int(t))")
                    .font(.system(size: 10, weight: .medium, design: .monospaced))
                    .foregroundStyle(.secondary)
                    .position(x: x, y: plot.maxY + 14)
            }

            // Y 轴标题：固定在绘图区上方，与 100% 刻度错开
            Text("转速 %")
                .font(.system(size: 10, weight: .semibold))
                .foregroundStyle(.secondary)
                .position(x: plot.minX - 26, y: 10)

            // X 轴标题：底部居中
            Text("温度 °C")
                .font(.system(size: 10, weight: .semibold))
                .foregroundStyle(.secondary)
                .position(x: plot.midX, y: size.height - 10)
        }
        .frame(width: size.width, height: size.height, alignment: .topLeading)
    }

    private func highRPMZone(in plot: CGRect) -> some View {
        let threshold = min(100, max(0, highRPMThresholdPercent))
        guard threshold < 100 else { return AnyView(EmptyView()) }

        let lineY = yPos(percent: threshold, in: plot)
        let zoneHeight = max(0, lineY - plot.minY)
        // 标签放在阈值线右侧内侧，避开左侧 Y 轴刻度
        let labelX = min(plot.maxX - 48, plot.minX + plot.width * 0.18)
        let labelY = lineY < plot.minY + 14 ? lineY + 10 : lineY - 10

        return AnyView(
            ZStack {
                if zoneHeight > 0 {
                    Rectangle()
                        .fill(Color.orange.opacity(0.05))
                        .frame(width: plot.width, height: zoneHeight)
                        .position(x: plot.midX, y: plot.minY + zoneHeight / 2)
                }

                Path { path in
                    path.move(to: CGPoint(x: plot.minX, y: lineY))
                    path.addLine(to: CGPoint(x: plot.maxX, y: lineY))
                }
                .stroke(Color.orange.opacity(0.5), style: StrokeStyle(lineWidth: 1, dash: [5, 4]))

                Text("\(Int(FanInfo.highRPMWarningThreshold))+ RPM")
                    .font(.system(size: 9, weight: .semibold, design: .rounded))
                    .foregroundStyle(.orange)
                    .padding(.horizontal, 5)
                    .padding(.vertical, 2)
                    .background(Color(nsColor: .controlBackgroundColor).opacity(0.92))
                    .clipShape(RoundedRectangle(cornerRadius: 3))
                    .position(x: labelX, y: labelY)
            }
        )
    }

    private func xPos(temp: Double, in plot: CGRect) -> CGFloat {
        let tx = (temp - tempRange.lowerBound) / (tempRange.upperBound - tempRange.lowerBound)
        return plot.minX + CGFloat(min(1, max(0, tx))) * plot.width
    }

    private func yPos(percent: Double, in plot: CGRect) -> CGFloat {
        let py = (percent - rpmRange.lowerBound) / (rpmRange.upperBound - rpmRange.lowerBound)
        return plot.maxY - CGFloat(min(1, max(0, py))) * plot.height
    }

    private func position(for point: CurvePoint, in plot: CGRect) -> CGPoint {
        position(temp: point.temperature, percent: point.rpmPercent, in: plot)
    }

    private func position(temp: Double, percent: Double, in plot: CGRect) -> CGPoint {
        let tx = (temp - tempRange.lowerBound) / (tempRange.upperBound - tempRange.lowerBound)
        let py = (percent - rpmRange.lowerBound) / (rpmRange.upperBound - rpmRange.lowerBound)
        let x = plot.minX + CGFloat(min(1, max(0, tx))) * plot.width
        let y = plot.maxY - CGFloat(min(1, max(0, py))) * plot.height
        return CGPoint(x: x, y: y)
    }

    private func temperature(for point: CGPoint, in plot: CGRect) -> Double {
        let t = Double((point.x - plot.minX) / max(plot.width, 1))
        let clamped = min(1, max(0, t))
        return clamped * (tempRange.upperBound - tempRange.lowerBound) + tempRange.lowerBound
    }

    private func percent(for point: CGPoint, in plot: CGRect) -> Double {
        let p = 1 - Double((point.y - plot.minY) / max(plot.height, 1))
        let clamped = min(1, max(0, p))
        return clamped * (rpmRange.upperBound - rpmRange.lowerBound) + rpmRange.lowerBound
    }
}
