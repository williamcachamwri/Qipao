import AppKit
import QipaoCore
import Support
import SwiftUI
import QipaoDesignSystem

// MARK: - 33⅓ 转黑胶唱机与 S 型金属万向唱臂

/// 拟真黑胶唱机视图，采用离屏栅格化沟槽纹理与合成层旋转以降低 GPU 开销。
struct DesktopVinylTurntableView: View {
    @Environment(DesktopAppModel.self) private var model: DesktopAppModel?
    @EnvironmentObject private var player: Player
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    let track: (any Playable)?
    let stageSide: CGFloat
    let isPlaying: Bool

    @State private var accumulatedDegrees: Double = 0
    @State private var rotationAnchorDate: Date = .now

    /// 33⅓ 转对应的每秒旋转角度（200 度/秒）。
    private static let degreesPerSecond: Double = 200.0

    /// 模拟四段曲目间隙的黑胶同心沟槽半径、透明度与线宽参数。
    fileprivate static let grooveRadii: [(ratio: CGFloat, opacity: Double, width: CGFloat)] = [
        // 外圈导入槽与第一轨
        (0.956, 0.13, 0.70), (0.938, 0.055, 0.45), (0.920, 0.075, 0.50), (0.902, 0.048, 0.45), (0.884, 0.085, 0.55),
        // 第二轨沟槽带
        (0.854, 0.095, 0.60), (0.836, 0.052, 0.45), (0.818, 0.078, 0.50), (0.800, 0.045, 0.45), (0.782, 0.072, 0.50),
        // 第三轨沟槽带
        (0.750, 0.105, 0.60), (0.732, 0.055, 0.45), (0.714, 0.080, 0.50), (0.696, 0.048, 0.45), (0.678, 0.070, 0.50),
        // 第四轨沟槽带
        (0.646, 0.090, 0.55), (0.626, 0.052, 0.45), (0.606, 0.076, 0.50), (0.586, 0.046, 0.45), (0.566, 0.068, 0.50),
        (0.546, 0.050, 0.45), (0.526, 0.082, 0.55),
        // 内圈导出闭锁槽
        (0.456, 0.115, 0.65)
    ]

    private var isWindowVisible: Bool {
        (model?.ui.isNowPlayingPresented ?? true) && !(model?.ui.isMainWindowOccluded ?? false)
    }

    private var isSpinning: Bool {
        isPlaying && !reduceMotion && isWindowVisible
    }

    var body: some View {
        let platterSide = stageSide * 0.915
        let discSide = platterSide * 0.962
        let deadwaxSide = discSide * 0.445
        let labelSide = discSide * 0.368
        let platterCenterOffset = CGSize(
            width: (stageSide - platterSide) * 0.28,
            height: (stageSide - platterSide) * 0.54
        )

        ZStack(alignment: .topLeading) {
            // 静态唱盘接触阴影与环境投影层
            ZStack {
                Circle()
                    .fill(.black.opacity(isPlaying ? 0.52 : 0.38))
                    .frame(width: platterSide * 0.98, height: platterSide * 0.98)
                    .blur(radius: 26)
                    .offset(y: 16)

                Circle()
                    .fill(.black.opacity(0.44))
                    .frame(width: platterSide * 0.99, height: platterSide * 0.99)
                    .blur(radius: 7)
                    .offset(y: 4)
            }
            .frame(width: platterSide, height: platterSide)
            .offset(platterCenterOffset)
            .allowsHitTesting(false)

            // 静态金属外盘、旋转黑胶盘面与固定世界空间高光叠加层
            ZStack {
                // 烟熏枪灰倒角铝合金外托盘（静止）
                Circle()
                    .fill(
                        LinearGradient(
                            colors: [
                                Color(white: 0.26),
                                Color(white: 0.09),
                                Color(white: 0.19),
                                Color(white: 0.06)
                            ],
                            startPoint: .topLeading,
                            endPoint: .bottomTrailing
                        )
                    )
                    .overlay {
                        Circle()
                            .strokeBorder(
                                AngularGradient(
                                    stops: [
                                        .init(color: .white.opacity(0.38), location: 0.00),
                                        .init(color: .white.opacity(0.08), location: 0.18),
                                        .init(color: .white.opacity(0.28), location: 0.38),
                                        .init(color: .white.opacity(0.05), location: 0.62),
                                        .init(color: .white.opacity(0.34), location: 0.84),
                                        .init(color: .white.opacity(0.38), location: 1.00)
                                    ],
                                    center: .center
                                ),
                                lineWidth: 1.4
                            )
                    }
                    .overlay {
                        Circle()
                            .inset(by: (platterSide - discSide) * 0.48)
                            .strokeBorder(.black.opacity(0.75), lineWidth: 1.5)
                    }

                // 黑胶基底、旋转离屏沟槽圆标与静止高光主轴
                ZStack {
                    Circle()
                        .fill(
                            RadialGradient(
                                stops: [
                                    .init(color: Color(red: 0.035, green: 0.036, blue: 0.040), location: 0.00),
                                    .init(color: Color(red: 0.045, green: 0.046, blue: 0.052), location: 0.42),
                                    .init(color: Color(red: 0.082, green: 0.084, blue: 0.092), location: 0.68),
                                    .init(color: Color(red: 0.052, green: 0.054, blue: 0.060), location: 0.90),
                                    .init(color: Color(red: 0.024, green: 0.025, blue: 0.030), location: 1.00)
                                ],
                                center: .center,
                                startRadius: labelSide * 0.45,
                                endRadius: discSide * 0.50
                            )
                        )

                    TimelineView(.animation(minimumInterval: 1.0 / 60.0, paused: !isSpinning)) { context in
                        let liveDegrees = currentDegrees(at: context.date)
                        VinylRotatingDiscTexture(
                            trackKey: track?.uniqueId ?? "",
                            track: track,
                            discSide: discSide,
                            deadwaxSide: deadwaxSide,
                            labelSide: labelSide
                        )
                        .equatable()
                        .rotationEffect(.degrees(liveDegrees))
                    }
                    .frame(width: discSide, height: discSide)
                    .compositingGroup()
                    .allowsHitTesting(false)

                    // 预栅格化的世界空间各向异性双扇高光与不锈钢中心主轴
                    VinylStaticSpecularOverlay(
                        discSide: discSide,
                        labelSide: labelSide
                    )
                    .equatable()
                    .allowsHitTesting(false)
                }
                .frame(width: discSide, height: discSide)
            }
            .frame(width: platterSide, height: platterSide)
            .offset(platterCenterOffset)
            .contentShape(.circle)
            .onTapGesture {
                player.toggle()
            }

            // S 型金属万向唱臂组件（独立订阅低频进度）
            TurntableTonearmProgressDriver(
                clock: player.clock,
                duration: player.duration,
                stageSide: stageSide,
                isPlaying: isPlaying,
                isVisible: isWindowVisible
            )
            .allowsHitTesting(false)
        }
        .frame(width: stageSide, height: stageSide)
        .onAppear {
            rotationAnchorDate = .now
        }
        .onChange(of: isSpinning) { wasSpinning, nowSpinning in
            let now = Date()
            if wasSpinning, !nowSpinning {
                accumulatedDegrees = (accumulatedDegrees + max(0, now.timeIntervalSince(rotationAnchorDate)) * Self.degreesPerSecond)
                    .truncatingRemainder(dividingBy: 360.0)
            }
            rotationAnchorDate = now
        }
        .onChange(of: track?.uniqueId) { _, _ in
            accumulatedDegrees = 0
            rotationAnchorDate = .now
        }
    }

    private func currentDegrees(at date: Date) -> Double {
        guard isSpinning else { return accumulatedDegrees }
        let delta = max(0, date.timeIntervalSince(rotationAnchorDate)) * Self.degreesPerSecond
        return (accumulatedDegrees + delta).truncatingRemainder(dividingBy: 360.0)
    }
}

/// 静态同心黑胶沟槽纹理层，按盘面尺寸单次栅格化为 Metal 纹理，切歌零重绘。
private struct VinylStaticGrooveRingsTexture: View, Equatable {
    nonisolated let discSide: CGFloat
    nonisolated let deadwaxSide: CGFloat
    nonisolated let labelSide: CGFloat

    var body: some View {
        ZStack {
            Circle()
                .strokeBorder(
                    AngularGradient(
                        stops: [
                            .init(color: .white.opacity(0.055), location: 0.00),
                            .init(color: .clear, location: 0.16),
                            .init(color: .white.opacity(0.035), location: 0.34),
                            .init(color: .clear, location: 0.52),
                            .init(color: .white.opacity(0.050), location: 0.72),
                            .init(color: .clear, location: 0.88),
                            .init(color: .white.opacity(0.055), location: 1.00)
                        ],
                        center: .center
                    ),
                    lineWidth: discSide * 0.25
                )
                .frame(width: discSide * 0.72, height: discSide * 0.72)

            ForEach(Array(DesktopVinylTurntableView.grooveRadii.enumerated()), id: \.offset) { _, g in
                Circle()
                    .strokeBorder(.white.opacity(g.opacity), lineWidth: g.width)
                    .frame(width: discSide * g.ratio, height: discSide * g.ratio)
            }

            Circle()
                .fill(
                    RadialGradient(
                        colors: [
                            Color(red: 0.030, green: 0.031, blue: 0.035),
                            Color(red: 0.048, green: 0.050, blue: 0.056)
                        ],
                        center: .center,
                        startRadius: labelSide * 0.50,
                        endRadius: deadwaxSide * 0.50
                    )
                )
                .frame(width: deadwaxSide, height: deadwaxSide)
                .overlay {
                    Circle()
                        .strokeBorder(.white.opacity(0.08), lineWidth: 0.5)
                }

            Circle()
                .fill(Color.black.opacity(0.65))
                .frame(width: labelSide + 5, height: labelSide + 5)
        }
        .frame(width: discSide, height: discSide)
        .drawingGroup()
    }
}

/// 静态世界空间双扇高光、外缘倒角与中心不锈钢主轴离屏缓存层。
private struct VinylStaticSpecularOverlay: View, Equatable {
    nonisolated let discSide: CGFloat
    nonisolated let labelSide: CGFloat

    var body: some View {
        ZStack {
            ZStack {
                Circle()
                    .fill(
                        AngularGradient(
                            stops: [
                                .init(color: .white.opacity(0.00), location: 0.00),
                                .init(color: .white.opacity(0.03), location: 0.05),
                                .init(color: .white.opacity(0.17), location: 0.115),
                                .init(color: .white.opacity(0.24), location: 0.145),
                                .init(color: .white.opacity(0.15), location: 0.175),
                                .init(color: .white.opacity(0.02), location: 0.24),
                                .init(color: .white.opacity(0.00), location: 0.50),
                                .init(color: .white.opacity(0.03), location: 0.55),
                                .init(color: .white.opacity(0.15), location: 0.615),
                                .init(color: .white.opacity(0.21), location: 0.645),
                                .init(color: .white.opacity(0.13), location: 0.675),
                                .init(color: .white.opacity(0.02), location: 0.74),
                                .init(color: .white.opacity(0.00), location: 1.00)
                            ],
                            center: .center,
                            angle: .degrees(-36)
                        )
                    )

                Circle()
                    .fill(
                        AngularGradient(
                            stops: [
                                .init(color: .clear, location: 0.00),
                                .init(color: Color(red: 0.78, green: 0.86, blue: 1.0).opacity(0.065), location: 0.36),
                                .init(color: .clear, location: 0.46),
                                .init(color: Color(red: 0.78, green: 0.86, blue: 1.0).opacity(0.055), location: 0.86),
                                .init(color: .clear, location: 0.96)
                            ],
                            center: .center,
                            angle: .degrees(-36)
                        )
                    )
            }
            .mask {
                ZStack {
                    Circle()
                        .frame(width: discSide * 0.985, height: discSide * 0.985)
                    Circle()
                        .frame(width: labelSide + 3, height: labelSide + 3)
                        .blendMode(.destinationOut)
                }
                .compositingGroup()
            }

            Circle()
                .strokeBorder(
                    LinearGradient(
                        colors: [
                            .white.opacity(0.32),
                            .white.opacity(0.04),
                            .black.opacity(0.55),
                            .white.opacity(0.18)
                        ],
                        startPoint: .topLeading,
                        endPoint: .bottomTrailing
                    ),
                    lineWidth: 1.2
                )

            ZStack {
                Circle()
                    .fill(Color.black.opacity(0.82))
                    .frame(width: 15, height: 15)

                Circle()
                    .fill(
                        AngularGradient(
                            colors: [
                                Color(white: 0.92),
                                Color(white: 0.42),
                                Color(white: 0.78),
                                Color(white: 0.28),
                                Color(white: 0.92)
                            ],
                            center: .center
                        )
                    )
                    .frame(width: 11.5, height: 11.5)
                    .shadow(color: .black.opacity(0.65), radius: 2, x: 0.5, y: 1.5)

                Circle()
                    .fill(
                        RadialGradient(
                            colors: [.white, Color(white: 0.58), Color(white: 0.24)],
                            center: UnitPoint(x: 0.35, y: 0.32),
                            startRadius: 0.5,
                            endRadius: 4.5
                        )
                    )
                    .frame(width: 6.5, height: 6.5)
            }
        }
        .frame(width: discSide, height: discSide)
        .drawingGroup()
    }
}

/// 离屏合成的旋转黑胶沟槽与中心圆标贴纸纹理，60fps 仅旋转单张 GPU 四边形。
private struct VinylRotatingDiscTexture: View, Equatable {
    nonisolated let trackKey: String
    let track: (any Playable)?
    nonisolated let discSide: CGFloat
    nonisolated let deadwaxSide: CGFloat
    nonisolated let labelSide: CGFloat

    nonisolated static func == (lhs: VinylRotatingDiscTexture, rhs: VinylRotatingDiscTexture) -> Bool {
        lhs.trackKey == rhs.trackKey
            && lhs.discSide == rhs.discSide
            && lhs.deadwaxSide == rhs.deadwaxSide
            && lhs.labelSide == rhs.labelSide
    }

    var body: some View {
        ZStack {
            VinylStaticGrooveRingsTexture(
                discSide: discSide,
                deadwaxSide: deadwaxSide,
                labelSide: labelSide
            )
            .equatable()

            ZStack {
                if let track {
                    DesktopArtworkView(track: track, side: labelSide, cornerRadius: labelSide * 0.5)
                } else {
                    Circle().fill(Color(white: 0.14))
                }

                Circle()
                    .fill(
                        RadialGradient(
                            stops: [
                                .init(color: .black.opacity(0.18), location: 0.00),
                                .init(color: .clear, location: 0.24),
                                .init(color: .clear, location: 0.82),
                                .init(color: .black.opacity(0.24), location: 1.00)
                            ],
                            center: .center,
                            startRadius: 2,
                            endRadius: labelSide * 0.50
                        )
                    )

                Circle()
                    .strokeBorder(
                        LinearGradient(
                            colors: [.black.opacity(0.32), .white.opacity(0.22)],
                            startPoint: .topLeading,
                            endPoint: .bottomTrailing
                        ),
                        lineWidth: 0.85
                    )
                    .frame(width: labelSide * 0.68, height: labelSide * 0.68)
            }
            .frame(width: labelSide, height: labelSide)
            .clipShape(.circle)
            .overlay {
                Circle()
                    .strokeBorder(.white.opacity(0.14), lineWidth: 0.6)
            }
        }
        .frame(width: discSide, height: discSide)
        .drawingGroup()
    }
}

/// 隔离唱臂进度的驱动叶子视图，窗口不可见时停止观察秒级时钟并对角度做步进量化。
private struct TurntableTonearmProgressDriver: View {
    let clock: PlayerProgressClock
    let duration: TimeInterval
    let stageSide: CGFloat
    let isPlaying: Bool
    let isVisible: Bool

    var body: some View {
        let rawProgress: Double = {
            guard isPlaying, isVisible, duration > 1 else { return 0 }
            let raw = min(max(Double(clock.elapsedSecond) / duration, 0), 1)
            return (raw * 40).rounded() / 40
        }()
        let angleDegrees = isPlaying ? (18.5 + rawProgress * 8.3) : 0.5
        DesktopTurntableTonearm(
            stageSide: stageSide,
            angleDegrees: angleDegrees,
            isStylusLowered: isPlaying
        )
    }
}

private struct DesktopTurntableTonearm: View {
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    let stageSide: CGFloat
    let angleDegrees: Double
    let isStylusLowered: Bool

    var body: some View {
        let pivotX = stageSide * 0.875
        let pivotY = stageSide * 0.155

        ZStack(alignment: .topLeading) {
            // 右上角固定金属万向底座塔台
            ZStack {
                Circle()
                    .fill(
                        RadialGradient(
                            colors: [Color(white: 0.24), Color(white: 0.08), Color(white: 0.05)],
                            center: UnitPoint(x: 0.35, y: 0.30),
                            startRadius: 2,
                            endRadius: 30
                        )
                    )
                    .frame(width: 54, height: 54)
                    .overlay {
                        Circle()
                            .strokeBorder(
                                LinearGradient(
                                    colors: [.white.opacity(0.32), .white.opacity(0.05), .white.opacity(0.18)],
                                    startPoint: .topLeading,
                                    endPoint: .bottomTrailing
                                ),
                                lineWidth: 1.0
                            )
                    }
                    .shadow(color: .black.opacity(0.55), radius: 10, x: -2, y: 5)

                Circle()
                    .strokeBorder(
                        AngularGradient(
                            colors: [
                                Color(white: 0.55),
                                Color(white: 0.18),
                                Color(white: 0.48),
                                Color(white: 0.15),
                                Color(white: 0.55)
                            ],
                            center: .center
                        ),
                        lineWidth: 2.2
                    )
                    .frame(width: 38, height: 38)

                Circle()
                    .fill(Color(white: 0.11))
                    .frame(width: 28, height: 28)
                    .overlay {
                        Circle().strokeBorder(.white.opacity(0.18), lineWidth: 0.7)
                    }
            }
            .position(x: pivotX, y: pivotY)

            // 预栅格化 S 型唱臂纹理层，通过 GPU 合成变换绕轴心旋转，避免每秒重跑模糊滤镜
            DesktopTurntableTonearmWand(
                stageSide: stageSide,
                isStylusLowered: isStylusLowered
            )
            .equatable()
            .rotationEffect(.degrees(angleDegrees), anchor: UnitPoint(x: 0.875, y: 0.155))
            .animation(reduceMotion ? nil : .spring(duration: 0.62, bounce: 0.08), value: angleDegrees)
            .animation(reduceMotion ? nil : .easeOut(duration: 0.28), value: isStylusLowered)
        }
    }
}

/// 零度基准预栅格化的 S 型金属唱臂、配重锤、唱头壳与投影层。
private struct DesktopTurntableTonearmWand: View, Equatable {
    nonisolated let stageSide: CGFloat
    nonisolated let isStylusLowered: Bool

    var body: some View {
        let pivotX = stageSide * 0.875
        let pivotY = stageSide * 0.155
        let armReach = stageSide * 0.575

        Canvas { context, _ in
            context.translateBy(x: pivotX, y: pivotY)

            func makeArmPath() -> Path {
                var p = Path()
                p.move(to: CGPoint(x: 0, y: -14))
                p.addLine(to: CGPoint(x: 0, y: armReach * 0.16))
                p.addCurve(
                    to: CGPoint(x: -17, y: armReach * 0.92),
                    control1: CGPoint(x: 15, y: armReach * 0.44),
                    control2: CGPoint(x: 8, y: armReach * 0.74)
                )
                return p
            }

            let sCurvePath = makeArmPath()

            // 唱臂投射在盘面上的柔和物理阴影
            let shadowOffsetX: CGFloat = isStylusLowered ? -3.5 : -7.5
            let shadowOffsetY: CGFloat = isStylusLowered ? 6.0 : 12.0
            let shadowBlur: CGFloat = isStylusLowered ? 4.5 : 8.5
            context.drawLayer { shadowLayer in
                shadowLayer.translateBy(x: shadowOffsetX, y: shadowOffsetY)
                shadowLayer.addFilter(.blur(radius: shadowBlur))
                shadowLayer.stroke(
                    sCurvePath,
                    with: .color(.black.opacity(isStylusLowered ? 0.52 : 0.38)),
                    style: StrokeStyle(lineWidth: 6.2, lineCap: .round, lineJoin: .round)
                )
            }

            // 尾部拉丝不锈钢配重轴与刻度环
            let stubRect = CGRect(x: -2.4, y: -34, width: 4.8, height: 22)
            context.fill(
                Path(roundedRect: stubRect, cornerRadius: 2),
                with: .linearGradient(
                    Gradient(colors: [Color(white: 0.35), Color(white: 0.78), Color(white: 0.28)]),
                    startPoint: CGPoint(x: -2.4, y: -24),
                    endPoint: CGPoint(x: 2.4, y: -24)
                )
            )

            let cwRect = CGRect(x: -9.5, y: -31, width: 19.0, height: 15.5)
            context.fill(
                Path(roundedRect: cwRect, cornerRadius: 3.2),
                with: .linearGradient(
                    Gradient(stops: [
                        .init(color: Color(white: 0.26), location: 0.00),
                        .init(color: Color(white: 0.86), location: 0.32),
                        .init(color: Color(white: 0.52), location: 0.62),
                        .init(color: Color(white: 0.20), location: 1.00)
                    ]),
                    startPoint: CGPoint(x: -9.5, y: -24),
                    endPoint: CGPoint(x: 9.5, y: -24)
                )
            )
            let gaugeRect = CGRect(x: -9.5, y: -19.2, width: 19.0, height: 3.4)
            context.fill(Path(gaugeRect), with: .color(Color(white: 0.11)))
            context.stroke(
                Path(roundedRect: cwRect, cornerRadius: 3.2),
                with: .color(.white.opacity(0.24)),
                lineWidth: 0.55
            )

            // 钛银圆管 S 型唱臂本体与高光脊线
            context.stroke(
                sCurvePath,
                with: .linearGradient(
                    Gradient(colors: [
                        Color(white: 0.42),
                        Color(white: 0.68),
                        Color(white: 0.46)
                    ]),
                    startPoint: CGPoint(x: -6, y: 0),
                    endPoint: CGPoint(x: 8, y: armReach)
                ),
                style: StrokeStyle(lineWidth: 5.2, lineCap: .round, lineJoin: .round)
            )
            context.stroke(
                sCurvePath,
                with: .linearGradient(
                    Gradient(colors: [
                        .white.opacity(0.92),
                        .white.opacity(0.72),
                        .white.opacity(0.86)
                    ]),
                    startPoint: CGPoint(x: 0, y: -10),
                    endPoint: CGPoint(x: -16, y: armReach * 0.92)
                ),
                style: StrokeStyle(lineWidth: 1.5, lineCap: .round, lineJoin: .round)
            )

            // 锁紧套环、哑光碳纤唱头壳、手指提柄与唱针指示点
            var hs = context
            hs.translateBy(x: -17, y: armReach * 0.92)
            hs.rotate(by: .degrees(24))

            let collarRect = CGRect(x: -4.0, y: -4.5, width: 8.0, height: 5.5)
            hs.fill(
                Path(roundedRect: collarRect, cornerRadius: 1.4),
                with: .linearGradient(
                    Gradient(colors: [Color(white: 0.35), Color(white: 0.92), Color(white: 0.38)]),
                    startPoint: CGPoint(x: -4, y: -2),
                    endPoint: CGPoint(x: 4, y: -2)
                )
            )

            var shellPath = Path()
            shellPath.move(to: CGPoint(x: -4.8, y: 0.5))
            shellPath.addLine(to: CGPoint(x: 4.8, y: 0.5))
            shellPath.addLine(to: CGPoint(x: 6.0, y: 21.0))
            shellPath.addLine(to: CGPoint(x: 3.4, y: 24.5))
            shellPath.addLine(to: CGPoint(x: -3.4, y: 24.5))
            shellPath.addLine(to: CGPoint(x: -6.0, y: 21.0))
            shellPath.closeSubpath()

            hs.fill(
                shellPath,
                with: .linearGradient(
                    Gradient(colors: [Color(white: 0.22), Color(white: 0.11)]),
                    startPoint: CGPoint(x: -5, y: 0),
                    endPoint: CGPoint(x: 5, y: 24)
                )
            )
            hs.stroke(shellPath, with: .color(.white.opacity(0.28)), lineWidth: 0.65)

            hs.fill(Path(roundedRect: CGRect(x: -1.1, y: 4.5, width: 2.2, height: 8.5), cornerRadius: 1.1),
                    with: .color(.black.opacity(0.55)))
            hs.fill(Path(ellipseIn: CGRect(x: -3.7, y: 14.2, width: 2.1, height: 2.1)),
                    with: .color(Color(white: 0.82)))
            hs.fill(Path(ellipseIn: CGRect(x: 1.6, y: 14.2, width: 2.1, height: 2.1)),
                    with: .color(Color(white: 0.82)))

            var fingerLift = Path()
            fingerLift.move(to: CGPoint(x: 5.2, y: 8.5))
            fingerLift.addCurve(
                to: CGPoint(x: 12.2, y: 4.0),
                control1: CGPoint(x: 9.0, y: 8.8),
                control2: CGPoint(x: 11.4, y: 7.2)
            )
            hs.stroke(
                fingerLift,
                with: .linearGradient(
                    Gradient(colors: [Color(white: 0.65), .white]),
                    startPoint: CGPoint(x: 5, y: 8),
                    endPoint: CGPoint(x: 12, y: 4)
                ),
                style: StrokeStyle(lineWidth: 1.6, lineCap: .round)
            )

            hs.fill(
                Path(ellipseIn: CGRect(x: -1.2, y: 24.0, width: 2.4, height: 2.8)),
                with: .color(isStylusLowered ? MusicTint.accent.opacity(0.90) : Color(white: 0.72))
            )

            // 顶部万向桥架与金属轴心顶盖
            let yokeRect = CGRect(x: -11.0, y: -4.2, width: 22.0, height: 8.4)
            context.fill(
                Path(roundedRect: yokeRect, cornerRadius: 3.0),
                with: .linearGradient(
                    Gradient(colors: [Color(white: 0.30), Color(white: 0.72), Color(white: 0.26)]),
                    startPoint: CGPoint(x: -11, y: -4),
                    endPoint: CGPoint(x: 11, y: 4)
                )
            )
            context.stroke(
                Path(roundedRect: yokeRect, cornerRadius: 3.0),
                with: .color(.white.opacity(0.32)),
                lineWidth: 0.6
            )

            let capRect = CGRect(x: -6.0, y: -6.0, width: 12.0, height: 12.0)
            context.fill(
                Path(ellipseIn: capRect),
                with: .radialGradient(
                    Gradient(colors: [.white, Color(white: 0.62), Color(white: 0.28)]),
                    center: CGPoint(x: -1.8, y: -1.8),
                    startRadius: 0.5,
                    endRadius: 7.0
                )
            )
        }
        .frame(width: stageSide, height: stageSide)
        .drawingGroup()
    }
}

// MARK: - 双轨道零碰撞像素级测量气氛弹幕

private final class PreparedDanmakuEntry: Identifiable, @unchecked Sendable {
    let id: String
    let comment: QipaoComment
    let avatarURL: URL?
    let clippedText: String
    let segments: [QipaoCommentSegment]
    let isImageOnly: Bool
    let allocatedWidth: CGFloat
    let offsetInLane: CGFloat

    init(
        id: String,
        comment: QipaoComment,
        avatarURL: URL?,
        clippedText: String,
        segments: [QipaoCommentSegment],
        isImageOnly: Bool,
        allocatedWidth: CGFloat,
        offsetInLane: CGFloat
    ) {
        self.id = id
        self.comment = comment
        self.avatarURL = avatarURL
        self.clippedText = clippedText
        self.segments = segments
        self.isImageOnly = isImageOnly
        self.allocatedWidth = allocatedWidth
        self.offsetInLane = offsetInLane
    }
}

private final class PreparedDanmakuLane: @unchecked Sendable {
    let laneIndex: Int
    let entries: [PreparedDanmakuEntry]
    let maxPillWidth: CGFloat
    let cycleLength: CGFloat
    let wrapCut: CGFloat
    let leadStartX: CGFloat
    let speed: Double

    init(
        laneIndex: Int,
        entries: [PreparedDanmakuEntry],
        maxPillWidth: CGFloat,
        cycleLength: CGFloat,
        wrapCut: CGFloat,
        leadStartX: CGFloat,
        speed: Double
    ) {
        self.laneIndex = laneIndex
        self.entries = entries
        self.maxPillWidth = maxPillWidth
        self.cycleLength = cycleLength
        self.wrapCut = wrapCut
        self.leadStartX = leadStartX
        self.speed = speed
    }
}

private struct VisibleDanmakuBullet: Identifiable {
    var id: String { entry.id }
    let entry: PreparedDanmakuEntry
    let x: CGFloat
    let y: CGFloat
    let opacity: Double
}

/// 缓存弹幕文本分词与像素宽度测量结果，避免缩放窗口时重复执行正则与字体度量。
private final class DanmakuMeasurementCache: @unchecked Sendable {
    struct Measured: Sendable {
        let clipped: String
        let segments: [QipaoCommentSegment]
        let isImageOnly: Bool
        let width: CGFloat
    }

    static let shared = DanmakuMeasurementCache()

    private let lock = NSLock()
    private var entries: [String: Measured] = [:]
    private var order: [String] = []
    private let capacity = 256

    func get(_ key: String) -> Measured? {
        lock.lock()
        defer { lock.unlock() }
        return entries[key]
    }

    func set(_ value: Measured, for key: String) {
        lock.lock()
        defer { lock.unlock() }
        if entries[key] == nil {
            order.append(key)
            if order.count > capacity, let oldest = order.first {
                order.removeFirst()
                entries.removeValue(forKey: oldest)
            }
        }
        entries[key] = value
    }
}

/// 播放页顶部双轨零碰撞气氛弹幕叠加层，按真实像素宽度排布轨道间距。
struct DesktopAtmosphereDanmakuOverlay: View {
    @Environment(DesktopAppModel.self) private var model
    @EnvironmentObject private var player: Player
    @EnvironmentObject private var catalog: QipaoCatalogController
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    let viewportWidth: CGFloat

    @State private var cachedLanes: [PreparedDanmakuLane] = []
    @State private var cachedLanesSignature: String = ""

    private static let maxCommentChars = 36
    private static let interPillGap: CGFloat = 84
    private static let measureFont = NSFont.systemFont(ofSize: 12.2, weight: .semibold)
    private static let countFont = NSFont.monospacedDigitSystemFont(ofSize: 10.2, weight: .semibold)

    private var activeComments: [QipaoComment] {
        guard let id = player.current?.uniqueId, !id.isEmpty else { return [] }
        return Array((catalog.danmakuCommentsCache[id] ?? []).prefix(24))
    }

    var body: some View {
        let width = max(viewportWidth, 640)
        let items = activeComments
        let currentTrackID = player.current?.uniqueId ?? ""
        let bucketedWidth = Int((width / 8.0).rounded()) * 8
        let lanesSig = "\(currentTrackID)|\(items.count)|\(items.first?.id ?? "")|\(bucketedWidth)"
        let lanes = (lanesSig == cachedLanesSignature) ? cachedLanes : Self.buildNonOverlappingLanes(from: items, viewportWidth: width)
        let isMotionPaused = !player.isPlaying || reduceMotion || model.ui.isMainWindowOccluded || !model.ui.isNowPlayingPresented

        ZStack(alignment: .topLeading) {
            Color.clear
                .frame(width: width, height: 64)
                .allowsHitTesting(false)

            if !lanes.isEmpty, model.ui.isNowPlayingPresented {
                DanmakuIsolatedStage(
                    lanes: lanes,
                    currentTrackID: currentTrackID,
                    width: width,
                    isExternallyPaused: isMotionPaused
                )
                .frame(width: width, height: 64)
                .compositingGroup()
            }
        }
        .frame(width: width, height: 64, alignment: .topLeading)
        .allowsHitTesting(model.ui.isNowPlayingPresented)
        .onAppear {
            if cachedLanesSignature != lanesSig {
                cachedLanes = lanes
                cachedLanesSignature = lanesSig
            }
        }
        .onChange(of: lanesSig) { _, newSig in
            guard cachedLanesSignature != newSig else { return }
            cachedLanes = Self.buildNonOverlappingLanes(from: activeComments, viewportWidth: max(viewportWidth, 640))
            cachedLanesSignature = newSig
        }
        .task(id: "\(currentTrackID)|\(player.isDanmakuEnabled)") {
            guard player.isDanmakuEnabled, let track = player.current else { return }
            await catalog.loadDanmakuCommentsIfNeeded(for: track)
        }
    }

    fileprivate static func visibleBullets(
        in lanes: [PreparedDanmakuLane],
        at t: Double,
        width: CGFloat
    ) -> [VisibleDanmakuBullet] {
        var result: [VisibleDanmakuBullet] = []
        result.reserveCapacity(8)
        for lane in lanes {
            let laneTravel = CGFloat(t * lane.speed)
            let y = CGFloat(lane.laneIndex) * 33
            for entry in lane.entries {
                let worldX = lane.leadStartX + entry.offsetInLane - laneTravel
                let shifted = worldX - lane.wrapCut
                let rem = shifted.truncatingRemainder(dividingBy: lane.cycleLength)
                let posRem = rem < 0 ? rem + lane.cycleLength : rem
                let wrappedX = posRem + lane.wrapCut

                let rightEdge = wrappedX + entry.allocatedWidth
                if rightEdge > -20 && wrappedX < width + 20 {
                    let leftFade = min(max(rightEdge / 90.0, 0), 1)
                    let rightFade = min(max((width - wrappedX) / 90.0, 0), 1)
                    result.append(
                        VisibleDanmakuBullet(
                            entry: entry,
                            x: wrappedX,
                            y: y,
                            opacity: Double(min(leftFade, rightFade))
                        )
                    )
                }
            }
        }
        return result
    }

    // MARK: - 像素级宽度测量与最短轨道贪心装箱

    private static func buildNonOverlappingLanes(
        from comments: [QipaoComment],
        viewportWidth: CGFloat
    ) -> [PreparedDanmakuLane] {
        guard !comments.isEmpty else { return [] }

        var laneEntries: [[PreparedDanmakuEntry]] = [[], []]
        var laneCursors: [CGFloat] = [0, 0]
        var laneMaxWidths: [CGFloat] = [180, 180]

        for item in comments {
            let measured = measureEntry(for: item)
            let targetLane = laneCursors[0] <= laneCursors[1] ? 0 : 1
            let entry = PreparedDanmakuEntry(
                id: item.id,
                comment: item,
                avatarURL: item.authorAvatarURL,
                clippedText: measured.clipped,
                segments: measured.segments,
                isImageOnly: measured.isImageOnly,
                allocatedWidth: measured.width,
                offsetInLane: laneCursors[targetLane]
            )
            laneEntries[targetLane].append(entry)
            laneCursors[targetLane] += measured.width + interPillGap
            if measured.width > laneMaxWidths[targetLane] {
                laneMaxWidths[targetLane] = measured.width
            }
        }

        var result: [PreparedDanmakuLane] = []
        for idx in 0..<2 where !laneEntries[idx].isEmpty {
            let maxW = laneMaxWidths[idx]
            let cycleLen = max(laneCursors[idx], viewportWidth + maxW + 140)
            let cut = -(maxW + 50)
            let startX = idx == 0 ? viewportWidth * 0.24 : viewportWidth * 0.44
            let speed = idx == 0 ? 45.0 : 39.0
            result.append(
                PreparedDanmakuLane(
                    laneIndex: idx,
                    entries: laneEntries[idx],
                    maxPillWidth: maxW,
                    cycleLength: cycleLen,
                    wrapCut: cut,
                    leadStartX: startX,
                    speed: speed
                )
            )
        }
        return result
    }

    private static func measureEntry(for comment: QipaoComment) -> DanmakuMeasurementCache.Measured {
        let cacheKey = "\(comment.id)|\(comment.countDigged)|\(AppLocalization.shared.language.rawValue)"
        if let hit = DanmakuMeasurementCache.shared.get(cacheKey) {
            return hit
        }

        let rawSingle = comment.content
            .replacingOccurrences(of: "\n", with: " ")
            .replacingOccurrences(of: "\r", with: " ")
            .replacingOccurrences(of: #"\s+"#, with: " ", options: .regularExpression)
            .trimmingCharacters(in: .whitespacesAndNewlines)

        let isImageOnly = rawSingle.isEmpty
        let displayString: String = {
            if isImageOnly {
                return "\(comment.authorName) · \(tr("分享了图片"))"
            }
            if rawSingle.count <= maxCommentChars {
                return rawSingle
            }
            return String(rawSingle.prefix(maxCommentChars - 1)) + "…"
        }()

        var contentWidth: CGFloat = 0
        let pretokenized: [QipaoCommentSegment]
        if isImageOnly {
            pretokenized = []
            contentWidth = ceil((displayString as NSString).size(withAttributes: [.font: measureFont]).width)
        } else {
            pretokenized = Array(QipaoEmojiCatalog.shared.tokenize(displayString, textExtra: nil).prefix(12))
            for seg in pretokenized {
                switch seg {
                case let .text(str), let .mention(str, _, _):
                    contentWidth += ceil((str as NSString).size(withAttributes: [.font: measureFont]).width) + 2
                case .emoji:
                    contentWidth += 17
                }
            }
        }

        let likes = comment.countDigged + 1
        let likeStr: String = {
            if comment.countDigged <= 0 { return "" }
            if likes >= 10_000 { return String(format: "%.1fw", Double(likes) / 10_000.0) }
            if likes >= 1_000 { return String(format: "%.1fk", Double(likes) / 10_000.0) }
            return "\(likes)"
        }()
        let likeTextW = likeStr.isEmpty
            ? 0
            : ceil((likeStr as NSString).size(withAttributes: [.font: countFont]).width) + 4

        // 头像、间距、红心、点赞数字与内边距总宽度上限计算
        let totalWidth = min(max(18 + 13 + contentWidth + 12 + likeTextW + 15 + 24, 110), 620)
        let built = DanmakuMeasurementCache.Measured(
            clipped: displayString,
            segments: pretokenized,
            isImageOnly: isImageOnly,
            width: ceil(totalWidth)
        )
        DanmakuMeasurementCache.shared.set(built, for: cacheKey)
        return built
    }
}

private struct DanmakuIsolatedStage: View {
    @EnvironmentObject private var player: Player
    @EnvironmentObject private var catalog: QipaoCatalogController

    let lanes: [PreparedDanmakuLane]
    let currentTrackID: String
    let width: CGFloat
    let isExternallyPaused: Bool

    @State private var isHovered = false
    @State private var likedIDs: Set<String> = []
    @State private var pausedElapsed: Double = 0
    @State private var anchorDate: Date = .now

    private var isPaused: Bool {
        isHovered || isExternallyPaused
    }

    var body: some View {
        TimelineView(.animation(minimumInterval: 1.0 / 30.0, paused: isPaused)) { context in
            let t = effectiveTime(at: context.date)
            let visible = DesktopAtmosphereDanmakuOverlay.visibleBullets(in: lanes, at: t, width: width)

            ZStack(alignment: .topLeading) {
                ForEach(visible) { bullet in
                    let entry = bullet.entry
                    let isLiked = likedIDs.contains(entry.id) || entry.comment.isDigged
                    DanmakuCachedPillView(
                        entryID: entry.id,
                        entry: entry,
                        isLiked: isLiked,
                        onToggleLike: { toggleLike(entry.comment) }
                    )
                    .equatable()
                    .opacity(bullet.opacity)
                    .offset(x: bullet.x, y: bullet.y)
                }
            }
            .frame(width: width, height: 64, alignment: .topLeading)
        }
        .frame(width: width, height: 64, alignment: .topLeading)
        .onHover { hovering in
            updatePauseState(wasPaused: isPaused, nextHovered: hovering, nextExternalPaused: isExternallyPaused)
        }
        .onChange(of: isExternallyPaused) { oldExt, newExt in
            updatePauseState(wasPaused: isHovered || oldExt, nextHovered: isHovered, nextExternalPaused: newExt)
        }
        .onChange(of: currentTrackID) { _, _ in
            pausedElapsed = 0
            anchorDate = .now
            seedLikedIDsFromStore()
        }
        .onChange(of: lanes.count) { _, _ in
            seedLikedIDsFromStore()
        }
        .onAppear {
            anchorDate = .now
            seedLikedIDsFromStore()
        }
    }

    private func seedLikedIDsFromStore() {
        var next = Set<String>()
        let store = QipaoCommentDiggStore.shared
        for lane in lanes {
            for entry in lane.entries where entry.comment.isDigged || store.isDigged(commentID: entry.id) {
                next.insert(entry.id)
            }
        }
        if likedIDs != next {
            likedIDs = next
        }
    }

    private func updatePauseState(wasPaused: Bool, nextHovered: Bool, nextExternalPaused: Bool) {
        let now = Date()
        let nextPaused = nextHovered || nextExternalPaused
        if !wasPaused && nextPaused {
            pausedElapsed += max(0, now.timeIntervalSince(anchorDate))
        }
        anchorDate = now
        isHovered = nextHovered
    }

    private func effectiveTime(at date: Date) -> Double {
        guard !isPaused else { return pausedElapsed }
        return pausedElapsed + max(0, date.timeIntervalSince(anchorDate))
    }

    private func toggleLike(_ comment: QipaoComment) {
        guard let track = player.current else { return }
        let currentlyLiked = likedIDs.contains(comment.id)
            || comment.isDigged
            || QipaoCommentDiggStore.shared.isDigged(commentID: comment.id)
        if currentlyLiked {
            likedIDs.remove(comment.id)
        } else {
            likedIDs.insert(comment.id)
        }
        let groupType = QipaoCommentService.groupType(forMediaType: track.qipaoMediaType)
        let baseline = currentlyLiked ? max(0, comment.countDigged - 1) : comment.countDigged
        let service = catalog.commentService
        Task {
            try? await service.setCommentDigged(
                trackID: track.uniqueId,
                groupType: groupType,
                commentID: comment.id,
                serviceID: comment.serviceID,
                currentCount: baseline,
                digged: !currentlyLiked
            )
        }
    }
}

/// 值等判重的气氛弹幕胶囊视图，60fps 横向滚动时零视图树重建。
private struct DanmakuCachedPillView: View, Equatable {
    nonisolated let entryID: String
    let entry: PreparedDanmakuEntry
    nonisolated let isLiked: Bool
    let onToggleLike: () -> Void

    nonisolated static func == (lhs: DanmakuCachedPillView, rhs: DanmakuCachedPillView) -> Bool {
        lhs.entryID == rhs.entryID && lhs.isLiked == rhs.isLiked
    }

    var body: some View {
        let comment = entry.comment
        let totalLikes = comment.countDigged + (isLiked && !comment.isDigged ? 1 : (!isLiked && comment.isDigged ? -1 : 0))

        HStack(spacing: 6.5) {
            if let avatarURL = entry.avatarURL {
                DesktopArtworkView(url: avatarURL, side: 18, cornerRadius: 9)
                    .frame(width: 18, height: 18)
                    .clipShape(.circle)
            } else {
                Circle()
                    .fill(.white.opacity(0.22))
                    .frame(width: 18, height: 18)
            }

            richText
                .lineLimit(1)
                .truncationMode(.tail)

            HStack(spacing: 2.5) {
                Image(systemName: isLiked ? "heart.fill" : "heart")
                    .font(.system(size: 10, weight: .semibold))
                    .foregroundStyle(isLiked ? MusicTint.accent : .white.opacity(0.65))

                if totalLikes > 0 {
                    Text(totalLikes >= 10_000
                         ? String(format: "%.1fw", Double(totalLikes) / 10_000.0)
                         : (totalLikes >= 1_000 ? String(format: "%.1fk", Double(totalLikes) / 10_000.0) : "\(totalLikes)"))
                        .font(.system(size: 10, weight: .medium).monospacedDigit())
                        .foregroundStyle(.white.opacity(0.66))
                        .fixedSize(horizontal: true, vertical: false)
                }
            }
        }
        .padding(.leading, 5)
        .padding(.trailing, 10)
        .frame(height: 26)
        .frame(maxWidth: entry.allocatedWidth, alignment: .leading)
        .background {
            ZStack {
                Capsule().fill(.black.opacity(0.46))
                Capsule().fill(
                    LinearGradient(
                        colors: [.white.opacity(0.14), .white.opacity(0.02)],
                        startPoint: .topLeading,
                        endPoint: .bottomTrailing
                    )
                )
            }
        }
        .overlay {
            Capsule()
                .strokeBorder(
                    LinearGradient(
                        colors: [
                            (isLiked ? MusicTint.accent : .white).opacity(0.32),
                            .white.opacity(0.10),
                        ],
                        startPoint: .topLeading,
                        endPoint: .bottomTrailing
                    ),
                    lineWidth: 0.65
                )
        }
        .contentShape(.capsule)
        .onTapGesture(perform: onToggleLike)
        .fixedSize(horizontal: true, vertical: false)
    }

    @ViewBuilder
    private var richText: some View {
        if entry.isImageOnly {
            Text(entry.clippedText)
                .font(.system(size: 12, weight: .medium))
                .foregroundStyle(.white.opacity(0.92))
                .lineLimit(1)
        } else {
            HStack(spacing: 1.5) {
                ForEach(Array(entry.segments.enumerated()), id: \.offset) { _, seg in
                    switch seg {
                    case let .text(str):
                        Text(str)
                            .font(.system(size: 12, weight: .medium))
                            .foregroundStyle(.white.opacity(0.93))
                            .lineLimit(1)
                    case let .mention(str, _, _):
                        Text(str)
                            .font(.system(size: 12, weight: .medium))
                            .foregroundStyle(.white.opacity(0.75))
                            .lineLimit(1)
                    case let .emoji(name, resourceName, _):
                        if let nsImg = QipaoEmojiCatalog.shared.image(forResourceName: resourceName) {
                            Image(nsImage: nsImg)
                                .resizable()
                                .interpolation(.high)
                                .scaledToFit()
                                .frame(width: 15, height: 15)
                        } else {
                            Text("[\(name)]")
                                .font(.system(size: 12, weight: .medium))
                                .foregroundStyle(.white.opacity(0.92))
                        }
                    }
                }
            }
        }
    }
}
