import AppKit
import QipaoCore
import Support
import SwiftUI
import TelegramDesignSystem

// MARK: - 三栏音频工作台（预设音效 / 10段均衡 / K歌伴奏）

enum DesktopAudioStudioTab: String, CaseIterable, Identifiable {
    case presets
    case equalizer
    case karaoke

    var id: String { rawValue }

    var title: String {
        switch self {
        case .presets: tr("预设音效")
        case .equalizer: tr("10段均衡")
        case .karaoke: tr("K歌伴奏")
        }
    }
}

struct DesktopAudioStudioView: View {
    @EnvironmentObject private var player: Player
    @State private var selectedTab: DesktopAudioStudioTab

    init(initialTab: DesktopAudioStudioTab = .presets) {
        _selectedTab = State(initialValue: initialTab)
    }

    var body: some View {
        let _ = AppLocalization.shared.language
        VStack(alignment: .leading, spacing: 12) {
            HStack(spacing: 10) {
                Picker("", selection: $selectedTab) {
                    ForEach(DesktopAudioStudioTab.allCases) { tab in
                        Text(tab.title).tag(tab)
                    }
                }
                .pickerStyle(.segmented)
                .labelsHidden()

                Spacer(minLength: 4)

                if player.isVocalSingActive || player.customEQProfile.isEnabled || player.audioEffect != .off {
                    Text(tr("实时生效中"))
                        .font(.system(size: 11, weight: .semibold))
                        .foregroundStyle(QipaoBrandTokens.sodaMint)
                }
            }

            switch selectedTab {
            case .presets:
                presetsContent
            case .equalizer:
                DesktopTenBandEqualizerSection()
            case .karaoke:
                DesktopVocalSingSection()
            }
        }
        .padding(15)
        .frame(width: 428)
        .onAppear {
            player.refreshAudioOutputDeviceState()
        }
    }

    private var presetsContent: some View {
        VStack(alignment: .leading, spacing: 12) {
            PlayerLiquidGlassGroup(spacing: 8) {
                LazyVGrid(
                    columns: [GridItem(.flexible(), spacing: 8), GridItem(.flexible(), spacing: 8)],
                    spacing: 8
                ) {
                    ForEach(QipaoAudioEffect.allCases) { preset in
                        let isSelected = !player.customEQProfile.isEnabled && player.audioEffect == preset
                        Button {
                            if player.customEQProfile.isEnabled {
                                var prof = player.customEQProfile
                                prof.isEnabled = false
                                player.customEQProfile = prof
                            }
                            player.audioEffect = preset
                        } label: {
                            HStack(spacing: 8) {
                                VStack(alignment: .leading, spacing: 3) {
                                    Text(preset.displayTitle)
                                        .font(.system(size: 13, weight: isSelected ? .semibold : .medium))
                                        .foregroundStyle(.primary)
                                        .lineLimit(1)

                                    Text(preset.subtitle)
                                        .font(.system(size: 11))
                                        .foregroundStyle(.secondary)
                                        .lineLimit(1)
                                }
                                Spacer(minLength: 4)
                                Image(systemName: isSelected ? "checkmark.circle.fill" : "circle")
                                    .font(.system(size: 14))
                                    .foregroundStyle(isSelected ? MusicTint.accent : Color.secondary.opacity(0.4))
                            }
                            .padding(.horizontal, 10)
                            .padding(.vertical, 9)
                        }
                        .buttonStyle(PlayerGlassRoundedTileButtonStyle(cornerRadius: 9, isSelected: isSelected))
                    }
                }
            }

            Divider()

            VStack(alignment: .leading, spacing: 8) {
                Toggle(isOn: $player.isChorusPreviewMode) {
                    VStack(alignment: .leading, spacing: 1.5) {
                        Text(tr("副歌巡航模式（抢先听高潮）"))
                            .font(.system(size: 12.5, weight: .medium))
                        Text(tr("自动从每首歌的副歌起点播放，副歌结束后平滑切至下一首"))
                            .font(.system(size: 11))
                            .foregroundStyle(.secondary)
                    }
                }
                .toggleStyle(.switch)
                .controlSize(.small)

                if let chorus = player.effectiveChorus {
                    let s = Int(chorus.start)
                    let e = Int(chorus.start + chorus.duration)
                    let windowStr = String(format: "%d:%02d – %d:%02d", s / 60, s % 60, e / 60, e % 60)
                    HStack {
                        Text(tr("当前高潮段落 \(windowStr)"))
                            .font(.system(size: 11).monospacedDigit())
                            .foregroundStyle(.secondary)
                        Spacer()
                        Button {
                            player.seekToChorus()
                        } label: {
                            Text(tr("立即跳至副歌"))
                                .font(.system(size: 11, weight: .semibold))
                                .foregroundStyle(MusicTint.accent)
                        }
                        .buttonStyle(
                            PlayerGlassCapsuleButtonStyle(
                                tint: MusicTint.accent,
                                horizontalPadding: 9,
                                verticalPadding: 3.5
                            )
                        )
                    }
                }

                Divider()
                    .padding(.vertical, 2)

                Toggle(isOn: $player.isLoudnessNormalizationEnabled) {
                    HStack {
                        Text(tr("智能音量均衡"))
                            .font(.system(size: 12.5, weight: .medium))
                        Spacer()
                    }
                }
                .toggleStyle(.switch)
                .controlSize(.small)

                HStack(spacing: 8) {
                    Text(tr("无缝淡入淡出"))
                        .font(.system(size: 12.5, weight: .medium))
                    Spacer()
                    Picker("", selection: Binding(
                        get: { Int(player.crossfadeSeconds.rounded()) },
                        set: { player.crossfadeSeconds = Double($0) }
                    )) {
                        Text(tr("关")).tag(0)
                        Text("2s").tag(2)
                        Text("4s").tag(4)
                        Text("6s").tag(6)
                        Text("8s").tag(8)
                    }
                    .pickerStyle(.segmented)
                    .labelsHidden()
                    .controlSize(.small)
                    .frame(width: 175)
                }
            }
            .padding(.horizontal, 2)
        }
    }
}

// MARK: - 10 段参量图示均衡器与输出设备独立记忆

struct DesktopTenBandEqualizerSection: View {
    @EnvironmentObject private var player: Player

    var body: some View {
        let _ = AppLocalization.shared.language
        let profile = player.customEQProfile

        VStack(alignment: .leading, spacing: 11) {
            // 顶部开关与预设菜单栏
            HStack(spacing: 8) {
                Toggle(tr("自定义 10 段参量均衡器"), isOn: Binding(
                    get: { player.customEQProfile.isEnabled },
                    set: { enabled in
                        var copy = player.customEQProfile
                        copy.isEnabled = enabled
                        player.customEQProfile = copy
                    }
                ))
                .toggleStyle(.switch)
                .controlSize(.small)
                .font(.system(size: 12.5, weight: .semibold))

                Spacer()

                Menu {
                    ForEach(QipaoCustomEQPreset.allCases) { preset in
                        Button(preset.displayTitle) {
                            var copy = player.customEQProfile
                            copy.applyPreset(preset)
                            player.customEQProfile = copy
                        }
                    }
                    Divider()
                    Button(tr("重置均衡器")) {
                        player.customEQProfile = QipaoCustomEQProfile(isEnabled: player.customEQProfile.isEnabled)
                    }
                } label: {
                    HStack(spacing: 4) {
                        Image(systemName: "waveform.path.ecg")
                            .font(.system(size: 10.5, weight: .semibold))
                        Text(tr("预设曲线"))
                            .font(.system(size: 11.5, weight: .medium))
                            .lineLimit(1)
                    }
                }
                .menuStyle(.borderlessButton)
                .menuIndicator(.hidden)
                .fixedSize()
                .padding(.horizontal, 10)
                .frame(height: 26)
                .modifier(DesktopNowPlayingGlassCapsule())
            }

            // 当前输出设备与独立记忆开关条
            HStack(spacing: 6) {
                Image(systemName: "headphones")
                    .font(.system(size: 11, weight: .semibold))
                    .foregroundStyle(MusicTint.accent)

                Text(player.activeOutputDeviceName)
                    .font(.system(size: 11.5, weight: .medium))
                    .foregroundStyle(.primary)
                    .lineLimit(1)

                Spacer()

                Toggle(tr("按输出设备自动记忆"), isOn: $player.rememberEQPerDevice)
                    .toggleStyle(.checkbox)
                    .controlSize(.small)
                    .font(.system(size: 11))
                    .foregroundStyle(.secondary)
            }
            .padding(.horizontal, 10)
            .padding(.vertical, 6)
            .background(Color.primary.opacity(0.045), in: .rect(cornerRadius: 7, style: .continuous))

            // 频响曲线预览与 10 路纵向推子
            VStack(spacing: 8) {
                TenBandResponseCurveView(
                    gains: profile.resolvedTenBandGains(fallbackEffect: player.audioEffect),
                    isEnabled: profile.isEnabled || player.audioEffect != .off
                )
                .equatable()
                .frame(height: 54)

                HStack(alignment: .top, spacing: 4) {
                    ForEach(0..<10, id: \.self) { idx in
                        VerticalEQBandFader(
                            label: QipaoCustomEQProfile.bandLabels[idx],
                            gainDB: Binding(
                                get: { player.customEQProfile.bandGainsDB[idx] },
                                set: { newVal in
                                    var copy = player.customEQProfile
                                    copy.isEnabled = true
                                    copy.bandGainsDB[idx] = newVal
                                    player.customEQProfile = copy
                                }
                            ),
                            isEnabled: profile.isEnabled
                        )
                    }
                }
            }
            .padding(.horizontal, 8)
            .padding(.vertical, 10)
            .background(Color.primary.opacity(0.035), in: .rect(cornerRadius: 10, style: .continuous))
            .overlay {
                RoundedRectangle(cornerRadius: 10, style: .continuous)
                    .strokeBorder(Color.primary.opacity(0.08), lineWidth: 0.5)
            }

            // 前置增益、超低频增强与立体声声场滑块
            VStack(spacing: 7) {
                compactLabeledSlider(
                    title: tr("前置增益"),
                    valueText: String(format: "%+.1f dB", profile.preampDB),
                    value: Binding(
                        get: { Double(player.customEQProfile.preampDB) },
                        set: { val in
                            var copy = player.customEQProfile
                            copy.isEnabled = true
                            copy.preampDB = Float(val)
                            player.customEQProfile = copy
                        }
                    ),
                    range: -12.0...12.0
                )

                compactLabeledSlider(
                    title: tr("超低频增强"),
                    valueText: "\(Int((profile.bassBoost * 100).rounded()))%",
                    value: Binding(
                        get: { Double(player.customEQProfile.bassBoost) },
                        set: { val in
                            var copy = player.customEQProfile
                            copy.bassBoost = Float(val)
                            player.customEQProfile = copy
                        }
                    ),
                    range: 0.0...1.0
                )

                compactLabeledSlider(
                    title: tr("立体声声场"),
                    valueText: "\(Int((profile.spatialWidth * 100).rounded()))%",
                    value: Binding(
                        get: { Double(player.customEQProfile.spatialWidth) },
                        set: { val in
                            var copy = player.customEQProfile
                            copy.spatialWidth = Float(val)
                            player.customEQProfile = copy
                        }
                    ),
                    range: 0.0...1.0
                )
            }
        }
    }

    private func compactLabeledSlider(
        title: String,
        valueText: String,
        value: Binding<Double>,
        range: ClosedRange<Double>
    ) -> some View {
        HStack(spacing: 10) {
            Text(title)
                .font(.system(size: 11.5, weight: .medium))
                .foregroundStyle(.secondary)
                .frame(width: 74, alignment: .leading)

            Slider(value: value, in: range)
                .controlSize(.small)
                .tint(MusicTint.accent)

            Text(valueText)
                .font(.system(size: 11, weight: .medium, design: .monospaced))
                .foregroundStyle(.secondary)
                .frame(width: 56, alignment: .trailing)
        }
    }
}

/// 缓存 10 段均衡器贝塞尔曲线路径，仅在频段增益或画布尺寸变化时重算。
@MainActor
private enum TenBandCurvePathCache {
    struct Entry {
        let gains: [Float]
        let size: CGSize
        let zeroLine: Path
        let curve: Path
        let fillPath: Path
    }

    private static var lastEntry: Entry?

    static func resolve(gains: [Float], size: CGSize) -> Entry {
        if let hit = lastEntry, hit.gains == gains, hit.size == size {
            return hit
        }

        let midY = size.height * 0.5
        var zeroLine = Path()
        zeroLine.move(to: CGPoint(x: 6, y: midY))
        zeroLine.addLine(to: CGPoint(x: size.width - 6, y: midY))

        guard gains.count == 10 else {
            let empty = Entry(gains: gains, size: size, zeroLine: zeroLine, curve: Path(), fillPath: Path())
            lastEntry = empty
            return empty
        }

        let stepX = (size.width - 24) / 9.0
        let pts: [CGPoint] = gains.enumerated().map { idx, db in
            let clamped = CGFloat(min(max(db, -15), 15))
            let x = 12 + CGFloat(idx) * stepX
            let y = midY - (clamped / 15.0) * (size.height * 0.43)
            return CGPoint(x: x, y: y)
        }

        var curve = Path()
        curve.move(to: pts[0])
        for i in 1..<pts.count {
            let prev = pts[i - 1]
            let cur = pts[i]
            let midX = (prev.x + cur.x) * 0.5
            curve.addCurve(
                to: cur,
                control1: CGPoint(x: midX, y: prev.y),
                control2: CGPoint(x: midX, y: cur.y)
            )
        }

        var fillPath = curve
        fillPath.addLine(to: CGPoint(x: pts[pts.count - 1].x, y: size.height))
        fillPath.addLine(to: CGPoint(x: pts[0].x, y: size.height))
        fillPath.closeSubpath()

        let built = Entry(gains: gains, size: size, zeroLine: zeroLine, curve: curve, fillPath: fillPath)
        lastEntry = built
        return built
    }
}

/// 值等判重的 10 段均衡频响曲线视图。
private struct TenBandResponseCurveView: View, Equatable {
    let gains: [Float]
    let isEnabled: Bool

    var body: some View {
        Canvas { ctx, size in
            let cached = TenBandCurvePathCache.resolve(gains: gains, size: size)
            ctx.stroke(cached.zeroLine, with: .color(.primary.opacity(0.10)), style: StrokeStyle(lineWidth: 0.6, dash: [3, 3]))
            guard gains.count == 10 else { return }

            let strokeColor = isEnabled ? MusicTint.accent : Color.secondary.opacity(0.45)
            ctx.fill(
                cached.fillPath,
                with: .linearGradient(
                    Gradient(colors: [strokeColor.opacity(0.24), strokeColor.opacity(0.0)]),
                    startPoint: CGPoint(x: 0, y: 0),
                    endPoint: CGPoint(x: 0, y: size.height)
                )
            )
            ctx.stroke(cached.curve, with: .color(strokeColor), style: StrokeStyle(lineWidth: 1.8, lineCap: .round))
        }
    }
}

private struct VerticalEQBandFader: View {
    let label: String
    @Binding var gainDB: Float
    let isEnabled: Bool

    private let trackHeight: CGFloat = 114

    var body: some View {
        VStack(spacing: 5) {
            Text(String(format: "%+.0f", gainDB))
                .font(.system(size: 9.5, weight: .medium, design: .monospaced))
                .foregroundStyle(abs(gainDB) > 0.3 && isEnabled ? .primary : .tertiary)

            GeometryReader { geo in
                let h = geo.size.height
                // 归一化增益值（0 对应底部，1 对应顶部）
                let normalized = CGFloat((min(max(gainDB, -12), 12) + 12.0) / 24.0)
                let knobY = h * (1.0 - normalized)
                let midY = h * 0.5

                ZStack {
                    // 推子底槽
                    Capsule()
                        .fill(Color.primary.opacity(0.11))
                        .frame(width: 4, height: h)

                    // 中心 0dB 刻度线
                    Rectangle()
                        .fill(Color.primary.opacity(0.22))
                        .frame(width: 10, height: 1)
                        .position(x: geo.size.width * 0.5, y: midY)

                    // 中心向推子延伸的增益高亮条
                    let activeHeight = abs(knobY - midY)
                    let activeCenterY = (knobY + midY) * 0.5
                    Capsule()
                        .fill(isEnabled ? MusicTint.accent : Color.secondary.opacity(0.45))
                        .frame(width: 4, height: max(2, activeHeight))
                        .position(x: geo.size.width * 0.5, y: activeCenterY)

                    // 圆形推子旋钮
                    Circle()
                        .fill(.white)
                        .frame(width: 12, height: 12)
                        .shadow(color: .black.opacity(0.28), radius: 2, y: 1)
                        .overlay {
                            Circle().strokeBorder(Color.black.opacity(0.14), lineWidth: 0.5)
                        }
                        .position(x: geo.size.width * 0.5, y: min(max(knobY, 6), h - 6))
                }
                .contentShape(.rect)
                .gesture(
                    DragGesture(minimumDistance: 0)
                        .onChanged { drag in
                            let frac = 1.0 - min(max(drag.location.y / max(h, 1), 0), 1)
                            let rawDB = Float(frac * 24.0 - 12.0)
                            let snapped = abs(rawDB) < 0.45 ? 0 : (rawDB * 2).rounded() / 2
                            gainDB = min(max(snapped, -12), 12)
                        }
                )
                .onTapGesture(count: 2) {
                    gainDB = 0
                }
            }
            .frame(height: trackHeight)

            Text(label)
                .font(.system(size: 9.5, weight: .semibold, design: .monospaced))
                .foregroundStyle(.secondary)
        }
        .frame(maxWidth: .infinity)
    }
}

// MARK: - 实时伴奏消原唱 K 歌模式

struct DesktopVocalSingSection: View {
    @EnvironmentObject private var player: Player

    /// 人声保留百分比（100% 为原唱，0% 为纯伴奏）。
    private var vocalRetentionPercent: Int {
        Int(((1.0 - player.vocalAttenuation) * 100.0).rounded())
    }

    var body: some View {
        let _ = AppLocalization.shared.language
        let isActive = player.isVocalSingActive

        VStack(alignment: .leading, spacing: 14) {
            HStack(alignment: .center) {
                VStack(alignment: .leading, spacing: 2.5) {
                    Text(tr("K歌 · 伴奏消原唱"))
                        .font(.system(size: 14, weight: .semibold))

                    Text(tr("智能保留鼓点与低频，实时消除居中主唱人声，配合逐字歌词畅享跟唱。"))
                        .font(.system(size: 11.5))
                        .foregroundStyle(.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                }

                Spacer(minLength: 8)

                Toggle("", isOn: Binding(
                    get: { player.isVocalSingActive },
                    set: { on in
                        player.vocalAttenuation = on ? 0.88 : 0.0
                    }
                ))
                .toggleStyle(.switch)
                .labelsHidden()
            }

            // 连续人声保留比例滑块
            VStack(alignment: .leading, spacing: 8) {
                HStack {
                    Label(tr("保留人声比例"), systemImage: isActive ? "music.mic" : "mic.slash")
                        .font(.system(size: 12.5, weight: .medium))
                        .foregroundStyle(isActive ? MusicTint.accent : .primary)

                    Spacer()

                    Text("\(vocalRetentionPercent)%")
                        .font(.system(size: 13, weight: .bold, design: .monospaced))
                        .foregroundStyle(isActive ? MusicTint.accent : .secondary)
                }

                Slider(
                    value: Binding(
                        get: { Double(1.0 - player.vocalAttenuation) },
                        set: { retention in
                            player.vocalAttenuation = Float(1.0 - min(max(retention, 0), 1))
                        }
                    ),
                    in: 0.0...1.0
                )
                .tint(MusicTint.accent)

                // 三档快捷人声预设胶囊
                PlayerLiquidGlassGroup(spacing: 8) {
                    HStack(spacing: 8) {
                        singPresetButton(
                            title: tr("纯伴奏"),
                            targetAttenuation: 0.96,
                            isSelected: player.vocalAttenuation >= 0.82
                        )
                        singPresetButton(
                            title: tr("导唱"),
                            targetAttenuation: 0.65,
                            isSelected: player.vocalAttenuation > 0.25 && player.vocalAttenuation < 0.82
                        )
                        singPresetButton(
                            title: tr("原唱"),
                            targetAttenuation: 0.0,
                            isSelected: player.vocalAttenuation <= 0.05
                        )
                    }
                }
            }
            .padding(12)
            .background(Color.primary.opacity(0.045), in: .rect(cornerRadius: 10, style: .continuous))
            .overlay {
                RoundedRectangle(cornerRadius: 10, style: .continuous)
                    .strokeBorder(
                        isActive ? MusicTint.accent.opacity(0.35) : Color.primary.opacity(0.08),
                        lineWidth: 0.6
                    )
            }
        }
    }

    private func singPresetButton(title: String, targetAttenuation: Float, isSelected: Bool) -> some View {
        Button {
            player.vocalAttenuation = targetAttenuation
        } label: {
            Text(title)
                .font(.system(size: 12, weight: isSelected ? .semibold : .medium))
                .frame(maxWidth: .infinity)
        }
        .buttonStyle(
            PlayerGlassCapsuleButtonStyle(
                tint: isSelected ? MusicTint.accent : nil,
                isProminent: isSelected,
                isSelected: isSelected,
                horizontalPadding: 10,
                verticalPadding: 6
            )
        )
    }
}

/// 播放页标题栏快捷 K 歌伴奏控制气泡窗。
struct DesktopNowPlayingSingPopover: View {
    @ObservedObject var player: Player

    var body: some View {
        DesktopVocalSingSection()
            .environmentObject(player)
            .padding(14)
            .frame(width: 348)
    }
}
