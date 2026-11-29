import AppKit
import QipaoCore
import Support
import SwiftUI
import TelegramDesignSystem

// MARK: - 1. Photorealistic 180g Audiophile 33⅓ RPM Vinyl Turntable & S-Curve Gimbal Tonearm (`黑胶唱机模式`)

/// Tactile 180g micro-groove vinyl turntable with machined outer sub-platter, 4-band LP track modulation rings,
/// deadwax run-out area, world-space dual-fan anisotropic specular reflections, embossed paper label stamper ring,
/// 3D stainless spindle, and a precision S-curve tubular metallic gimbal tonearm.
struct DesktopVinylTurntableView: View {
    @EnvironmentObject private var player: Player
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    let track: (any Playable)?
    let stageSide: CGFloat
    let isPlaying: Bool

    @State private var accumulatedDegrees: Double = 0
    @State private var rotationAnchorDate: Date = .now

    /// 33⅓ RPM = `0.5555...` rev/s = `200°/s`.
    private static let degreesPerSecond: Double = 200.0

    /// Realistic concentric groove radii (`0.456..0.956`) grouped into 4 LP song bands with subtle dead-space gaps.
    fileprivate static let grooveRadii: [(ratio: CGFloat, opacity: Double, width: CGFloat)] = [
        // Outer lead-in & Track 1
        (0.956, 0.13, 0.70), (0.938, 0.055, 0.45), (0.920, 0.075, 0.50), (0.902, 0.048, 0.45), (0.884, 0.085, 0.55),
        // Band gap 1 -> Track 2
        (0.854, 0.095, 0.60), (0.836, 0.052, 0.45), (0.818, 0.078, 0.50), (0.800, 0.045, 0.45), (0.782, 0.072, 0.50),
        // Band gap 2 -> Track 3
        (0.750, 0.105, 0.60), (0.732, 0.055, 0.45), (0.714, 0.080, 0.50), (0.696, 0.048, 0.45), (0.678, 0.070, 0.50),
        // Band gap 3 -> Track 4
        (0.646, 0.090, 0.55), (0.626, 0.052, 0.45), (0.606, 0.076, 0.50), (0.586, 0.046, 0.45), (0.566, 0.068, 0.50),
        (0.546, 0.050, 0.45), (0.526, 0.082, 0.55),
        // Run-out deadwax lock groove
        (0.456, 0.115, 0.65)
    ]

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
            // 1. Deep multi-stage physical elevation & contact shadows (static, rasterized once)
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

            // 2. Machined Audiophile Sub-Platter + Spinning 180g Vinyl Record
            // Static sub-platter, world-space specular lobes, and spindle stay OUTSIDE TimelineView;
            // ONLY the pre-rasterized Metal disc quad rotates at 60fps!
            ZStack {
                // 2A. Smoked gunmetal + diamond-chamfered aluminum outer platter lip (stationary)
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

                // 2B. 180g Pressed Virgin Black PVC Vinyl Base + Rotating Metal-Cached Groove/Label Disc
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

                    DesktopIsolatedAnimationHost(width: discSide, height: discSide) {
                        TimelineView(.animation(minimumInterval: 1.0 / 60.0, paused: !isPlaying || reduceMotion)) { context in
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
                    }
                    .frame(width: discSide, height: discSide)
                    .allowsHitTesting(false)

                    // 2C. World-Space Anisotropic Dual-Bowtie Specular Light Lobes (stationary)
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
                    .allowsHitTesting(false)

                    // 2D. Glossy outer vinyl lead-in bevel catchlight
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

                    // 2E. Fixed 3D Machined Stainless-Steel Center Spindle Pin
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
            }
            .frame(width: platterSide, height: platterSide)
            .offset(platterCenterOffset)
            .contentShape(.circle)
            .onTapGesture {
                player.toggle()
            }

            // 3. Precision S-Curve Tubular Metallic Gimbal Tonearm Assembly (isolated progress observer)
            TurntableTonearmProgressDriver(
                clock: player.clock,
                duration: player.duration,
                stageSide: stageSide,
                isPlaying: isPlaying
            )
            .allowsHitTesting(false)
        }
        .frame(width: stageSide, height: stageSide)
        .onAppear {
            rotationAnchorDate = .now
        }
        .onChange(of: isPlaying) { wasPlaying, nowPlaying in
            let now = Date()
            if wasPlaying, !nowPlaying {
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
        guard isPlaying, !reduceMotion else { return accumulatedDegrees }
        let delta = max(0, date.timeIntervalSince(rotationAnchorDate)) * Self.degreesPerSecond
        return (accumulatedDegrees + delta).truncatingRemainder(dividingBy: 360.0)
    }
}

/// Pre-composited Metal texture (`drawingGroup`) for the 22 concentric vinyl grooves + center paper label,
/// so 60fps rotation transforms a single GPU quad with zero per-frame vector tessellation.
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

private struct TurntableTonearmProgressDriver: View {
    let clock: PlayerProgressClock
    let duration: TimeInterval
    let stageSide: CGFloat
    let isPlaying: Bool

    var body: some View {
        let rawProgress = duration > 1 ? min(max(Double(clock.elapsedSecond) / duration, 0), 1) : 0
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
        let armReach = stageSide * 0.575

        ZStack(alignment: .topLeading) {
            // 1. Multi-Ring Anodized Gimbal Base Tower (Anchored at Top-Right)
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

            // 2. Articulated S-Curve Tubular Metallic Armwand + Counterweight + Headshell
            Canvas { context, _ in
                let pivot = CGPoint(x: pivotX, y: pivotY)
                context.translateBy(x: pivot.x, y: pivot.y)
                context.rotate(by: .degrees(angleDegrees))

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

                // Pass A: Soft physical shadow cast onto the spinning vinyl below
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

                // Pass B: Rear counterweight stub + cylindrical brushed-steel counterweight barrel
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

                // Pass C: 3D Cylindrical Titanium-Silver S-Curve Armwand (Base tube + Specular crest)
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

                // Pass D: Precision Headshell Collar + Matte-Carbon Angled Headshell + Cartridge + Finger Lift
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

                // Pass E: Top Gimbal Bridge Yoke & Machined Pivot Cap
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
            .animation(reduceMotion ? nil : .spring(duration: 0.62, bounce: 0.08), value: angleDegrees)
            .animation(reduceMotion ? nil : .easeOut(duration: 0.28), value: isStylusLowered)
        }
    }
}

// MARK: - 2. Collision-Free Measured 2-Lane Atmosphere Comment Danmaku (`气氛弹幕`)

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

/// Hosts a localized 60fps animation subtree inside its own transparent `NSHostingView` (`sizingOptions = []`),
/// preventing per-frame `ViewGraph.beginNextUpdate` invalidations from propagating into the 15,000-node Main Window
/// `NSToolbar` (`FlexCoreInteractionModifier`) graph while preserving 100% identical rendering, hover, and clicks.
private struct DesktopIsolatedAnimationHost<Content: View>: NSViewRepresentable {
    let width: CGFloat
    let height: CGFloat
    let content: Content

    init(width: CGFloat, height: CGFloat, @ViewBuilder content: () -> Content) {
        self.width = width
        self.height = height
        self.content = content()
    }

    func makeNSView(context: Context) -> NSHostingView<Content> {
        let hv = NSHostingView(rootView: content)
        hv.sizingOptions = []
        hv.wantsLayer = true
        hv.layer?.backgroundColor = NSColor.clear.cgColor
        hv.frame = NSRect(x: 0, y: 0, width: width, height: height)
        return hv
    }

    func updateNSView(_ nsView: NSHostingView<Content>, context: Context) {
        nsView.rootView = content
        if nsView.frame.size != NSSize(width: width, height: height) {
            nsView.frame.size = NSSize(width: width, height: height)
        }
    }
}

/// Quiet, 2-lane collision-free atmospheric comment ribbon near the top of Now Playing (`气氛弹幕`).
/// Measures every comment pill's true pixel width (`NSFont`) and schedules cumulative non-overlapping offsets
/// per lane with an `84pt` minimum gap so two comments NEVER collide or overlap at any timestamp.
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
        let lanesSig = "\(currentTrackID)|\(items.count)|\(items.first?.id ?? "")|\(Int(width.rounded()))"
        let lanes = (lanesSig == cachedLanesSignature) ? cachedLanes : Self.buildNonOverlappingLanes(from: items, viewportWidth: width)
        let isMotionPaused = !player.isPlaying || reduceMotion || model.ui.isMainWindowOccluded

        ZStack(alignment: .topLeading) {
            Color.clear
                .frame(width: width, height: 64)
                .allowsHitTesting(false)

            if !lanes.isEmpty {
                DesktopIsolatedAnimationHost(width: width, height: 64) {
                    DanmakuIsolatedStage(
                        lanes: lanes,
                        currentTrackID: currentTrackID,
                        width: width,
                        isExternallyPaused: isMotionPaused
                    )
                    .environmentObject(player)
                    .environmentObject(catalog)
                    .environment(\.colorScheme, .dark)
                }
                .frame(width: width, height: 64)
            }
        }
        .frame(width: width, height: 64, alignment: .topLeading)
        .onAppear {
            if cachedLanesSignature != lanesSig {
                cachedLanes = lanes
                cachedLanesSignature = lanesSig
            }
        }
        .onChange(of: lanesSig) { _, newSig in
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

    // MARK: - Exact Pixel Width Measurement & Shortest-Lane Packing

    private static func buildNonOverlappingLanes(
        from comments: [QipaoComment],
        viewportWidth: CGFloat
    ) -> [PreparedDanmakuLane] {
        guard !comments.isEmpty else { return [] }

        var laneEntries: [[PreparedDanmakuEntry]] = [[], []]
        var laneCursors: [CGFloat] = [0, 0]
        var laneMaxWidths: [CGFloat] = [180, 180]

        for item in comments {
            let (clipped, segments, isImageOnly, measuredWidth) = measureEntry(for: item)
            let targetLane = laneCursors[0] <= laneCursors[1] ? 0 : 1
            let entry = PreparedDanmakuEntry(
                id: item.id,
                comment: item,
                avatarURL: item.authorAvatarURL,
                clippedText: clipped,
                segments: segments,
                isImageOnly: isImageOnly,
                allocatedWidth: measuredWidth,
                offsetInLane: laneCursors[targetLane]
            )
            laneEntries[targetLane].append(entry)
            laneCursors[targetLane] += measuredWidth + interPillGap
            if measuredWidth > laneMaxWidths[targetLane] {
                laneMaxWidths[targetLane] = measuredWidth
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

    private static func measureEntry(for comment: QipaoComment) -> (clipped: String, segments: [QipaoCommentSegment], isImageOnly: Bool, width: CGFloat) {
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

        // Avatar (18) + spacings (13) + heart (12) + likeTextW + horizontal padding (15) + safety cushion (24)
        let totalWidth = min(max(18 + 13 + contentWidth + 12 + likeTextW + 15 + 24, 110), 620)
        return (displayString, pretokenized, isImageOnly, ceil(totalWidth))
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
        TimelineView(.animation(minimumInterval: 1.0 / 60.0, paused: isPaused)) { context in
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
            likedIDs = []
            pausedElapsed = 0
            anchorDate = .now
        }
        .onAppear {
            anchorDate = .now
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
        let currentlyLiked = likedIDs.contains(comment.id) || comment.isDigged
        if currentlyLiked {
            likedIDs.remove(comment.id)
        } else {
            likedIDs.insert(comment.id)
        }
        let service = catalog.commentService
        Task {
            try? await service.setCommentDigged(
                trackID: track.uniqueId,
                commentID: comment.id,
                digged: !currentlyLiked
            )
        }
    }
}

/// Equatable + Metal-composited (`drawingGroup`) Danmaku capsule so 60fps horizontal scrolling
/// translates pre-rendered GPU quads with zero `Button` / `DesktopArtworkView` / `URL` rebuilds per frame.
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
        .background(.black.opacity(0.48), in: .capsule)
        .overlay {
            Capsule()
                .strokeBorder(.white.opacity(0.20), lineWidth: 0.55)
        }
        .shadow(color: .black.opacity(0.24), radius: 6, y: 2)
        .padding(8)
        .drawingGroup()
        .padding(-8)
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
