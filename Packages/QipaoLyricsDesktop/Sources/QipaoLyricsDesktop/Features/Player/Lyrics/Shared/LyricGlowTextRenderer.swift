import QipaoLyrics
import SwiftUI

nonisolated struct LyricTimingTextAttribute: TextAttribute, Hashable, Sendable {
    let startTime: TimeInterval
    let endTime: TimeInterval
    let syllableStartTime: TimeInterval
    let syllableEndTime: TimeInterval
    let characterIndex: Int
    let characterCount: Int
    let wordStartTime: TimeInterval
    let wordEndTime: TimeInterval
    let wordCharacterIndex: Int
    let wordCharacterCount: Int
    let usesWordTimingForLongTone: Bool
    let isWhitespace: Bool
}

struct LyricFocusOpacityEndpoints: Equatable, Sendable {
    let deselected: Double
    let selected: Double
    let selectedUpcoming: Double

    func relativeUpcomingOpacity(at progress: Double) -> Double {
        let progress = Self.unit(progress)
        let outer = deselected + (selected - deselected) * progress
        let upcoming = deselected
            + (selectedUpcoming - deselected) * progress
        guard outer > 0 else { return 0 }
        return Self.unit(upcoming / outer)
    }

    private static func unit(_ value: Double) -> Double {
        guard value.isFinite else { return 0 }
        return min(max(value, 0), 1)
    }
}

/// 在排版坐标系中绘制逐字水平扫光、音节上浮与长音错峰膨胀辉光合成效果。
struct LyricGlowTextRenderer: TextRenderer {
    struct Style: Equatable, Sendable {
        let glowRadius: CGFloat
        let glowOpacity: Double
        let glowsLongSyllablesOnly: Bool
        let longSyllableDetectionMode:
            LyricsLongSyllableDetectionMode
        let longSyllableDurationThreshold: TimeInterval
        let unplayedOpacity: Double
        let focusOpacityEndpoints: LyricFocusOpacityEndpoints?
        let maximumUnplayedBlurRadius: CGFloat
        let playedRise: CGFloat
        let maximumLongSyllableScale: CGFloat
        let longSyllableExpansionPadding: CGFloat
        let highlightGradientWidth: CGFloat
        let lineProgressionGradientFeather: CGFloat?
        let highlightGradientReduction: CGFloat
        let lineFinishProgressAnimationDuration: TimeInterval?
        let liftMode: LyricsLiftMode

        fileprivate var drawsGlow: Bool {
            glowRadius > 0 && glowOpacity > 0
        }
    }

    struct LayoutConfiguration: Equatable, Sendable {
        let width: CGFloat?
        let centersLines: Bool
        let trailingVisualOverflow: CGFloat

        init(
            width: CGFloat?,
            centersLines: Bool,
            trailingVisualOverflow: CGFloat = 0
        ) {
            self.width = width
            self.centersLines = centersLines
            self.trailingVisualOverflow = trailingVisualOverflow
        }

        fileprivate var constrainedWidth: CGFloat? {
            guard let width, width.isFinite, width > 0 else { return nil }
            return width
        }
    }

    static let glowTailDuration: TimeInterval = 0.55

    var playbackTime: TimeInterval
    let style: Style
    let layoutConfiguration: LayoutConfiguration
    let appliesTimingEffects: Bool
    var timingEffectsStrength: Double

    var animatableData: AnimatablePair<Double, Double> {
        get {
            AnimatablePair(
                playbackTime,
                timingEffectsStrength
            )
        }
        set {
            playbackTime = newValue.first
            timingEffectsStrength = newValue.second
        }
    }

    var displayPadding: EdgeInsets {
        let padding = style.glowRadius * Metrics.displayPaddingMultiplier
        let expansionPadding = max(style.longSyllableExpansionPadding, 0)
        return EdgeInsets(
            top: padding + max(style.playedRise, 0) + expansionPadding,
            leading: padding + expansionPadding,
            bottom: padding + expansionPadding,
            trailing:
                padding
                + expansionPadding
                + max(layoutConfiguration.trailingVisualOverflow, 0)
        )
    }

    func draw(layout: Text.Layout, in context: inout GraphicsContext) {
        let effectsStrength = effectiveTimingEffectsStrength
        if layoutConfiguration.centersLines {
            // 居中歌词绘制前抵消左侧光栅化显示内边距，保证可见字形中心与布局中心重合。
            context.translateBy(x: -displayPadding.leading, y: 0)
        }

        let drawingScale = LyricLineFitting.drawingScale(
            for: layout,
            constrainedWidth: layoutConfiguration.constrainedWidth,
            trailingSafety: style.longSyllableExpansionPadding
        )
        for line in layout {
            var lineContext = context
            if let transform = LyricLineFitting.drawingTransform(
                for: line,
                scale: drawingScale,
                centersLine: layoutConfiguration.centersLines
            ) {
                lineContext.concatenate(transform)
            }

            if effectsStrength > 0,
               style.lineProgressionGradientFeather != nil {
                drawAppleMusicLine(
                    line,
                    effectsStrength: effectsStrength,
                    in: &lineContext
                )
            } else {
                drawRuns(
                    in: line,
                    effectsStrength: effectsStrength,
                    context: &lineContext
                )
            }
        }
    }

    private func drawRuns(
        in line: Text.Layout.Line,
        effectsStrength: Double,
        context: inout GraphicsContext
    ) {
        for run in line {
            var runContext = context
            applyRubyOffset(for: run, to: &runContext)
            if effectsStrength > 0 {
                draw(
                    run,
                    effectsStrength: effectsStrength,
                    in: &runContext
                )
            } else {
                runContext.draw(run)
            }
        }
    }

    /// 沉浸模式按整条视觉行单次合成遮罩与长音辉光，消除逐字符离屏图层开销。
    private func drawAppleMusicLine(
        _ line: Text.Layout.Line,
        effectsStrength: Double,
        in context: inout GraphicsContext
    ) {
        let revealMask = appleMusicLineRevealMask(for: line)
        var preparedRuns: ContiguousArray<PreparedTimedRun> = []
        preparedRuns.reserveCapacity(48)
        var straddlingUnionBounds = CGRect.null
        var hasStraddlingRuns = false
        var hasGlowingRuns = false

        for run in line {
            guard let timing = run[LyricTimingTextAttribute.self] else {
                var runContext = context
                applyRubyOffset(for: run, to: &runContext)
                runContext.draw(run)
                continue
            }

            let state = visualState(for: timing)
            let bounds = run.typographicBounds.rect
            let rubyOffset = run[LyricRubyPlacementTextAttribute.self]?.horizontalOffset ?? 0
            let verticalLift = liftOffset(at: state.liftProgress) * CGFloat(effectsStrength)
            let expansionScale = 1 + (state.expansionScale - 1) * CGFloat(effectsStrength)
            let rawExpansionOffset = expansionOffset(
                layoutDirection: run.layoutDirection,
                bounds: bounds,
                emphasis: state.emphasis
            )
            let expansionOffset = CGSize(
                width: rawExpansionOffset.width * CGFloat(effectsStrength),
                height: rawExpansionOffset.height * CGFloat(effectsStrength)
            )
            let glowStrength = state.glowStrength * effectsStrength

            let phase: RunRevealPhase
            if let revealMask, timing.startTime <= revealMask.activePhraseEndTime {
                if revealMask.layoutDirection == .rightToLeft {
                    if bounds.maxX <= revealMask.frontX - revealMask.featherWidth {
                        phase = .unplayed
                    } else if bounds.minX >= revealMask.frontX {
                        phase = .revealed
                    } else {
                        phase = .straddling
                    }
                } else {
                    if bounds.minX >= revealMask.frontX + revealMask.featherWidth {
                        phase = .unplayed
                    } else if bounds.maxX <= revealMask.frontX {
                        phase = .revealed
                    } else {
                        phase = .straddling
                    }
                }
            } else {
                phase = .unplayed
            }

            if phase == .straddling, bounds.width > 0, bounds.height > 0 {
                let shiftedBounds = bounds.offsetBy(
                    dx: rubyOffset + expansionOffset.width,
                    dy: verticalLift + expansionOffset.height
                )
                straddlingUnionBounds = straddlingUnionBounds.isNull
                    ? shiftedBounds
                    : straddlingUnionBounds.union(shiftedBounds)
                hasStraddlingRuns = true
            }
            if phase != .unplayed, glowStrength >= 0.08, style.drawsGlow {
                hasGlowingRuns = true
            }

            preparedRuns.append(
                PreparedTimedRun(
                    run: run,
                    bounds: bounds,
                    rubyOffset: rubyOffset,
                    verticalLift: verticalLift,
                    expansionScale: expansionScale,
                    expansionOffset: expansionOffset,
                    glowStrength: glowStrength,
                    phase: phase
                )
            )
        }

        guard !preparedRuns.isEmpty else { return }

        // 第一遍直接绘制未唱与羽化过渡基底字形，零离屏纹理分配。
        var unplayedContext = context
        unplayedContext.opacity = resolvedUnplayedOpacity(effectsStrength: effectsStrength)
        for item in preparedRuns where item.phase != .revealed {
            drawPreparedRun(item, in: &unplayedContext)
        }

        // 第二遍直接绘制已完全扫过的清晰亮白字形。
        for item in preparedRuns where item.phase == .revealed {
            drawPreparedRun(item, in: &context)
        }

        // 第三遍整行共享单一线性渐变遮罩绘制羽化前锋字形。
        if hasStraddlingRuns, let revealMask, !straddlingUnionBounds.isNull {
            let padY = abs(style.playedRise) + max(style.longSyllableExpansionPadding, 0) + 10
            let clipRect = straddlingUnionBounds.insetBy(dx: -8, dy: -padY)
            let startPoint: CGPoint
            let endPoint: CGPoint
            if revealMask.layoutDirection == .rightToLeft {
                startPoint = CGPoint(x: revealMask.frontX - revealMask.featherWidth, y: clipRect.midY)
                endPoint = CGPoint(x: revealMask.frontX, y: clipRect.midY)
            } else {
                startPoint = CGPoint(x: revealMask.frontX, y: clipRect.midY)
                endPoint = CGPoint(x: revealMask.frontX + revealMask.featherWidth, y: clipRect.midY)
            }

            var featherContext = context
            featherContext.clipToLayer { maskContext in
                maskContext.fill(
                    Path(clipRect),
                    with: .linearGradient(
                        revealMask.gradient,
                        startPoint: startPoint,
                        endPoint: endPoint
                    )
                )
            }
            for item in preparedRuns where item.phase == .straddling {
                drawPreparedRun(item, in: &featherContext)
            }
        }

        // 第四遍仅在存在长音强调时整行共享单一高斯模糊层合成辉光。
        if hasGlowingRuns, let revealMask {
            let radius = style.glowRadius * 0.72
            if radius > 0 {
                var glowContext = context
                glowContext.blendMode = .plusLighter
                glowContext.addFilter(.blur(radius: radius))
                glowContext.drawLayer { layer in
                    for item in preparedRuns where item.phase != .unplayed && item.glowStrength >= 0.08 {
                        let coverage: Double
                        if item.phase == .revealed {
                            coverage = 1.0
                        } else if revealMask.layoutDirection == .rightToLeft {
                            let span = max(item.bounds.width + revealMask.featherWidth, 1)
                            coverage = unitProgress(Double((item.bounds.maxX - (revealMask.frontX - revealMask.featherWidth)) / span))
                        } else {
                            let span = max(item.bounds.width + revealMask.featherWidth, 1)
                            coverage = unitProgress(Double((revealMask.frontX + revealMask.featherWidth - item.bounds.minX) / span))
                        }
                        let op = min(style.glowOpacity * item.glowStrength * coverage * 1.18, 1.0)
                        guard op >= 0.025 else { continue }
                        var itemLayer = layer
                        itemLayer.opacity = op
                        drawPreparedRun(item, in: &itemLayer)
                    }
                }
            }
        }
    }

    private func resolvedUnplayedOpacity(effectsStrength: Double) -> Double {
        if let endpoints = style.focusOpacityEndpoints {
            return endpoints.relativeUpcomingOpacity(at: effectsStrength)
        }
        let unplayedOpacity = min(max(style.unplayedOpacity, 0), 1)
        return 1 - (1 - unplayedOpacity) * effectsStrength
    }

    private func drawPreparedRun(
        _ item: PreparedTimedRun,
        in context: inout GraphicsContext
    ) {
        var runContext = context
        if item.rubyOffset != 0 {
            runContext.translateBy(x: item.rubyOffset, y: 0)
        }
        if abs(item.verticalLift) > 0.005 {
            runContext.translateBy(x: 0, y: item.verticalLift)
        }
        if item.expansionScale > 1.0002
            || abs(item.expansionOffset.width) > 0.01
            || abs(item.expansionOffset.height) > 0.01 {
            applyExpansion(
                to: &runContext,
                scale: item.expansionScale,
                anchor: CGPoint(x: item.bounds.midX, y: item.bounds.midY),
                offset: item.expansionOffset
            )
        }
        runContext.draw(item.run)
    }

    private func applyRubyOffset(
        for run: Text.Layout.Run,
        to context: inout GraphicsContext
    ) {
        let horizontalOffset =
            run[LyricRubyPlacementTextAttribute.self]?
                .horizontalOffset ?? 0
        guard horizontalOffset != 0 else { return }
        context.translateBy(x: horizontalOffset, y: 0)
    }

    /// 计算连贯乐句亚像素扫光前锋，跨空格平滑推进并在真实换气停顿处精准驻留。
    private func appleMusicLineRevealMask(
        for line: Text.Layout.Line
    ) -> RevealMask? {
        struct TimedSpan {
            let startTime: TimeInterval
            let endTime: TimeInterval
            let minX: CGFloat
            let maxX: CGFloat
        }

        var spans: ContiguousArray<TimedSpan> = []
        spans.reserveCapacity(48)
        var direction: LayoutDirection = .leftToRight
        var hasDirection = false

        for run in line {
            guard let timing = run[LyricTimingTextAttribute.self] else { continue }
            let bounds = run.typographicBounds.rect
            guard bounds.width.isFinite, bounds.width > 0 else { continue }
            if !hasDirection {
                direction = run.layoutDirection
                hasDirection = true
            }
            let offset = run[LyricRubyPlacementTextAttribute.self]?.horizontalOffset ?? 0
            spans.append(
                TimedSpan(
                    startTime: timing.startTime,
                    endTime: max(timing.endTime, timing.startTime),
                    minX: bounds.minX + offset,
                    maxX: bounds.maxX + offset
                )
            )
        }

        guard let first = spans.first, playbackTime >= first.startTime else {
            return nil
        }

        let pauseThreshold: TimeInterval = 0.18
        var phraseStartIdx = 0
        var phraseEndIdx = 0

        for idx in 1..<spans.count {
            let gap = spans[idx].startTime - spans[idx - 1].endTime
            if gap > pauseThreshold {
                if playbackTime < spans[idx].startTime {
                    break
                }
                phraseStartIdx = idx
            }
            phraseEndIdx = idx
        }

        let phraseFirst = spans[phraseStartIdx]
        let phraseLast = spans[phraseEndIdx]
        let featherWidth = max(
            style.lineProgressionGradientFeather ?? Metrics.minimumRevealFeatherWidth,
            Metrics.minimumRevealFeatherWidth
        )

        var cursorX: CGFloat = direction == .rightToLeft ? phraseFirst.maxX : phraseFirst.minX
        for idx in phraseStartIdx...phraseEndIdx {
            let s = spans[idx]
            if playbackTime < s.startTime {
                if idx > phraseStartIdx {
                    let prev = spans[idx - 1]
                    let gapDur = s.startTime - prev.endTime
                    if gapDur > 0 {
                        let gapProg = CGFloat(unitProgress((playbackTime - prev.endTime) / gapDur))
                        cursorX = direction == .rightToLeft
                            ? prev.minX - (prev.minX - s.maxX) * gapProg
                            : prev.maxX + (s.minX - prev.maxX) * gapProg
                    }
                }
                break
            }
            if playbackTime >= s.endTime {
                cursorX = direction == .rightToLeft ? s.minX : s.maxX
                continue
            }
            let dur = s.endTime - s.startTime
            let prog = dur > 0 ? CGFloat(unitProgress((playbackTime - s.startTime) / dur)) : 1
            cursorX = direction == .rightToLeft
                ? s.maxX - (s.maxX - s.minX) * prog
                : s.minX + (s.maxX - s.minX) * prog
            break
        }

        let frontX: CGFloat
        if direction == .rightToLeft {
            let phraseStartEdge = phraseFirst.maxX
            let phraseEndEdge = phraseLast.minX
            let phraseWidth = max(phraseStartEdge - phraseEndEdge, 1)
            let phraseFrac = min(max((phraseStartEdge - cursorX) / phraseWidth, 0), 1)
            let leadPullback = featherWidth * (1 - phraseFrac)
            frontX = cursorX + leadPullback
        } else {
            let phraseStartEdge = phraseFirst.minX
            let phraseEndEdge = phraseLast.maxX
            let phraseWidth = max(phraseEndEdge - phraseStartEdge, 1)
            let phraseFrac = min(max((cursorX - phraseStartEdge) / phraseWidth, 0), 1)
            let leadPullback = featherWidth * (1 - phraseFrac)
            frontX = cursorX - leadPullback
        }

        return RevealMask(
            frontX: frontX,
            featherWidth: featherWidth,
            activePhraseEndTime: phraseLast.endTime,
            gradient: highlightGradient(
                reduction: 0,
                layoutDirection: direction
            ),
            layoutDirection: direction
        )
    }

    private func revealMask(
        for run: Text.Layout.Run,
        timing: LyricTimingTextAttribute
    ) -> RevealMask? {
        guard !timing.isWhitespace,
              playbackTime >= timing.startTime else {
            return nil
        }

        let bounds = run.typographicBounds.rect
        guard bounds.width.isFinite,
              bounds.width > 0 else {
            return nil
        }

        let progress = LyricHighlightRevealProgress.progress(
            playbackTime: playbackTime,
            timing: timing,
            detectionMode: style.longSyllableDetectionMode,
            durationThreshold: style.longSyllableDurationThreshold,
            lineFinishProgressAnimationDuration:
                style.lineFinishProgressAnimationDuration
        )
        let gradientWidth = style.highlightGradientWidth.isFinite
            ? max(style.highlightGradientWidth, 0.1)
            : Metrics.defaultHighlightGradientWidth
        let gradientReduction = style.highlightGradientReduction.isFinite
            ? min(max(style.highlightGradientReduction, 0), 1)
            : Metrics.defaultHighlightGradientReduction
        let featherWidth: CGFloat
        if let fixedFeather = style.lineProgressionGradientFeather,
           fixedFeather.isFinite,
           fixedFeather > 0 {
            featherWidth = max(
                fixedFeather,
                Metrics.minimumRevealFeatherWidth
            )
        } else {
            featherWidth = max(
                bounds.width * gradientWidth,
                Metrics.minimumRevealFeatherWidth
            )
        }
        let direction = run.layoutDirection
        let frontX: CGFloat
        if direction == .rightToLeft {
            frontX = bounds.maxX + featherWidth
                - (bounds.width + featherWidth) * CGFloat(progress)
        } else {
            frontX = bounds.minX - featherWidth
                + (bounds.width + featherWidth) * CGFloat(progress)
        }

        return RevealMask(
            frontX: frontX,
            featherWidth: featherWidth,
            activePhraseEndTime: timing.endTime,
            gradient: highlightGradient(
                reduction: Double(gradientReduction),
                layoutDirection: direction
            ),
            layoutDirection: direction
        )
    }

    private static let cachedLTRGradients: [Gradient] = (0...100).map { step in
        makeHighlightGradient(reduction: Double(step) / 100.0, layoutDirection: .leftToRight)
    }
    private static let cachedRTLGradients: [Gradient] = (0...100).map { step in
        makeHighlightGradient(reduction: Double(step) / 100.0, layoutDirection: .rightToLeft)
    }

    private func highlightGradient(
        reduction: Double,
        layoutDirection: LayoutDirection
    ) -> Gradient {
        let clamped = reduction.isFinite ? min(max(reduction, 0), 1) : 0
        let bucket = min(max(Int((clamped * 100).rounded()), 0), 100)
        return layoutDirection == .rightToLeft
            ? Self.cachedRTLGradients[bucket]
            : Self.cachedLTRGradients[bucket]
    }

    private static func makeHighlightGradient(
        reduction: Double,
        layoutDirection: LayoutDirection
    ) -> Gradient {
        let reduction = min(max(reduction, 0), 1)
        let stopCount = Metrics.highlightGradientStopCount
        let stops = (0...stopCount).map { index in
            let location = Double(index) / Double(stopCount)
            let distanceFromFront = layoutDirection == .rightToLeft
                ? 1 - location
                : location
            let remainingHighlight = 1 - distanceFromFront
            let opacity = remainingHighlight
                * (1 - reduction * distanceFromFront)

            return Gradient.Stop(
                color: .white.opacity(opacity),
                location: CGFloat(location)
            )
        }
        return Gradient(stops: stops)
    }

    private func draw(
        _ run: Text.Layout.Run,
        effectsStrength: Double,
        in context: inout GraphicsContext
    ) {
        guard let timing = run[LyricTimingTextAttribute.self] else {
            context.draw(run)
            return
        }

        let state = visualState(for: timing)
        let bounds = run.typographicBounds.rect
        var runContext = context
        applyLift(
            to: &runContext,
            progress: state.liftProgress,
            effectsStrength: effectsStrength
        )
        let expansionScale =
            1
            + (state.expansionScale - 1)
                * CGFloat(effectsStrength)
        let rawExpansionOffset = expansionOffset(
            layoutDirection: run.layoutDirection,
            bounds: bounds,
            emphasis: state.emphasis
        )
        let expansionOffset = CGSize(
            width:
                rawExpansionOffset.width
                * CGFloat(effectsStrength),
            height:
                rawExpansionOffset.height
                * CGFloat(effectsStrength)
        )
        if expansionScale != 1 || expansionOffset != .zero {
            applyExpansion(
                to: &runContext,
                scale: expansionScale,
                anchor: CGPoint(x: bounds.midX, y: bounds.midY),
                offset: expansionOffset
            )
        }

        let glowStrength = state.glowStrength * effectsStrength
        let revealMask = revealMask(for: run, timing: timing)
        guard let revealMask else {
            drawUnplayed(
                run,
                blurRadius: 0,
                effectsStrength: effectsStrength,
                in: &runContext
            )
            return
        }

        let isHidden = revealMask.layoutDirection == .rightToLeft
            ? (bounds.maxX <= revealMask.frontX - revealMask.featherWidth)
            : (bounds.minX >= revealMask.frontX + revealMask.featherWidth)
        if isHidden {
            drawUnplayed(
                run,
                blurRadius: 0,
                effectsStrength: effectsStrength,
                in: &runContext
            )
            return
        }

        let isFullyRevealed = revealMask.layoutDirection == .rightToLeft
            ? (bounds.minX >= revealMask.frontX)
            : (bounds.maxX <= revealMask.frontX)
        if isFullyRevealed && glowStrength < 0.08 {
            runContext.draw(run)
            return
        }

        drawUnplayed(
            run,
            blurRadius: 0,
            effectsStrength: effectsStrength,
            in: &runContext
        )
        drawPlayed(
            run,
            revealMask: revealMask,
            glowStrength: glowStrength,
            in: &runContext
        )
    }

    private func visualState(
        for timing: LyricTimingTextAttribute
    ) -> RunVisualState {
        let rawProgress = playedProgress(for: timing)
        let emphasis = LyricLongToneEmphasis.state(
            playbackTime: playbackTime,
            timing: timing,
            detectionMode: style.longSyllableDetectionMode,
            durationThreshold: style.longSyllableDurationThreshold
        )
        let glowStrength: Double
        if style.drawsGlow, emphasis.isLongTone {
            glowStrength = emphasis.envelope * emphasis.glowAmount
        } else if style.drawsGlow,
                  !style.glowsLongSyllablesOnly,
                  rawProgress > 0 {
            glowStrength = ordinaryGlowStrength(
                for: timing,
                rawProgress: rawProgress
            )
        } else {
            glowStrength = 0
        }

        return RunVisualState(
            liftProgress: liftProgress(for: timing),
            expansionScale: 1
                + (max(style.maximumLongSyllableScale, 1) - 1)
                    * CGFloat(
                        emphasis.envelope
                            * emphasis.expansionAmount
                    ),
            emphasis: emphasis,
            unplayedBlurRadius: unplayedBlurRadius(for: timing),
            glowStrength: glowStrength
        )
    }

    private func liftProgress(
        for timing: LyricTimingTextAttribute
    ) -> Double {
        let liftStartTime = style.liftMode == .word
            ? timing.wordStartTime
            : timing.startTime
        let liftEndTime = style.liftMode == .word
            ? timing.wordEndTime
            : timing.endTime
        guard playbackTime > liftStartTime else { return 0 }

        let transitionEndTime = liftEndTime
            + Metrics.liftContinuationDuration
        let transitionDuration = transitionEndTime - liftStartTime
        guard transitionDuration > 0 else { return 1 }
        return smootherStep(
            (playbackTime - liftStartTime) / transitionDuration
        )
    }

    private func expansionOffset(
        layoutDirection: LayoutDirection,
        bounds: CGRect,
        emphasis: LyricLongToneEmphasis.State
    ) -> CGSize {
        emphasis.expansionOffset(
            layoutDirection: layoutDirection,
            glyphBounds: bounds
        )
    }

    private func drawUnplayed(
        _ run: Text.Layout.Run,
        blurRadius: CGFloat,
        effectsStrength: Double,
        in context: inout GraphicsContext
    ) {
        var unplayedContext = context
        if let endpoints = style.focusOpacityEndpoints {
            unplayedContext.opacity = endpoints.relativeUpcomingOpacity(
                at: effectsStrength
            )
        } else {
            let unplayedOpacity = min(
                max(style.unplayedOpacity, 0),
                1
            )
            unplayedContext.opacity =
                1 - (1 - unplayedOpacity) * effectsStrength
        }
        if blurRadius > 0 {
            unplayedContext.addFilter(.blur(radius: blurRadius))
        }
        unplayedContext.draw(run)
    }

    private func drawPlayed(
        _ run: Text.Layout.Run,
        revealMask: RevealMask,
        glowStrength: Double,
        in context: inout GraphicsContext
    ) {
        if glowStrength >= 0.08 {
            context.drawLayer { layer in
                drawGlow(
                    for: run,
                    revealMask: revealMask,
                    strength: glowStrength,
                    in: &layer
                )
                var textContext = layer
                drawRevealed(
                    run,
                    revealMask: revealMask,
                    in: &textContext
                )
            }
        } else {
            var textContext = context
            drawRevealed(
                run,
                revealMask: revealMask,
                in: &textContext
            )
        }
    }

    private func applyLift(
        to context: inout GraphicsContext,
        progress: Double,
        effectsStrength: Double
    ) {
        let verticalOffset =
            liftOffset(at: progress)
            * CGFloat(effectsStrength)
        guard abs(verticalOffset) > 0.01 else { return }
        context.translateBy(x: 0, y: verticalOffset)
    }

    private func applyExpansion(
        to context: inout GraphicsContext,
        scale: CGFloat,
        anchor: CGPoint,
        offset: CGSize
    ) {
        let smoothScale = max(scale, 1)
        guard smoothScale > 1.0002 || abs(offset.width) > 0.01 || abs(offset.height) > 0.01 else { return }
        context.concatenate(
            CGAffineTransform(
                a: smoothScale,
                b: 0,
                c: 0,
                d: smoothScale,
                tx: anchor.x * (1 - smoothScale) + offset.width,
                ty: anchor.y * (1 - smoothScale) + offset.height
            )
        )
    }

    private func liftOffset(
        at progress: Double
    ) -> CGFloat {
        -max(style.playedRise, 0)
            * CGFloat(unitProgress(progress))
    }

    private func drawGlow(
        for run: Text.Layout.Run,
        revealMask: RevealMask,
        strength: Double,
        in context: inout GraphicsContext
    ) {
        let baseOpacity = style.glowOpacity * strength
        guard baseOpacity >= 0.025 else { return }

        // 采用单次加亮高斯模糊合成替代双层叠加离屏模糊，在苹果芯片上减半纹理带宽开销。
        drawGlowLayer(
            for: run,
            revealMask: revealMask,
            radius: style.glowRadius * 0.72,
            opacity: min(baseOpacity * 1.18, 1),
            in: &context
        )
    }

    private func drawGlowLayer(
        for run: Text.Layout.Run,
        revealMask: RevealMask,
        radius: CGFloat,
        opacity: Double,
        in context: inout GraphicsContext
    ) {
        guard radius > 0, opacity > 0 else { return }

        var glowContext = context
        glowContext.opacity = opacity
        glowContext.blendMode = .plusLighter
        glowContext.addFilter(.blur(radius: radius))
        glowContext.drawLayer { layer in
            drawRevealed(
                run,
                revealMask: revealMask,
                in: &layer
            )
        }
    }

    private func drawRevealed(
        _ run: Text.Layout.Run,
        revealMask: RevealMask,
        in context: inout GraphicsContext
    ) {
        let bounds = run.typographicBounds.rect
        guard bounds.width > 0, bounds.height > 0 else { return }

        let isHidden = revealMask.layoutDirection == .rightToLeft
            ? (bounds.maxX <= revealMask.frontX - revealMask.featherWidth)
            : (bounds.minX >= revealMask.frontX + revealMask.featherWidth)
        guard !isHidden else { return }

        let isFullyRevealed = revealMask.layoutDirection == .rightToLeft
            ? (bounds.minX >= revealMask.frontX)
            : (bounds.maxX <= revealMask.frontX)
        if isFullyRevealed {
            context.draw(run)
            return
        }

        let startPoint: CGPoint
        let endPoint: CGPoint

        if revealMask.layoutDirection == .rightToLeft {
            startPoint = CGPoint(
                x: revealMask.frontX - revealMask.featherWidth,
                y: bounds.midY
            )
            endPoint = CGPoint(
                x: revealMask.frontX,
                y: bounds.midY
            )
        } else {
            startPoint = CGPoint(
                x: revealMask.frontX,
                y: bounds.midY
            )
            endPoint = CGPoint(
                x: revealMask.frontX + revealMask.featherWidth,
                y: bounds.midY
            )
        }

        context.clipToLayer { maskContext in
            maskContext.fill(
                Path(bounds),
                with: .linearGradient(
                    revealMask.gradient,
                    startPoint: startPoint,
                    endPoint: endPoint
                )
            )
        }
        context.draw(run)
    }

    private func unplayedBlurRadius(
        for timing: LyricTimingTextAttribute
    ) -> CGFloat {
        guard style.maximumUnplayedBlurRadius > 0,
              playbackTime < timing.startTime else {
            return 0
        }

        let leadTime = timing.startTime - playbackTime
        let distance = smootherStep(
            leadTime / Metrics.unplayedBlurLeadDuration
        )
        let blurFraction = Metrics.minimumUnplayedBlurFraction
            + (1 - Metrics.minimumUnplayedBlurFraction) * distance
        return style.maximumUnplayedBlurRadius * CGFloat(blurFraction)
    }

    private func playedProgress(
        for timing: LyricTimingTextAttribute
    ) -> Double {
        guard playbackTime >= timing.startTime else { return 0 }
        guard playbackTime < timing.endTime else { return 1 }

        let duration = timing.endTime - timing.startTime
        guard duration > 0 else { return 1 }
        return unitProgress((playbackTime - timing.startTime) / duration)
    }

    private func ordinaryGlowStrength(
        for timing: LyricTimingTextAttribute,
        rawProgress: Double
    ) -> Double {
        if playbackTime <= timing.endTime {
            let attack = smootherStep(
                rawProgress / Metrics.glowAttackProgress
            )
            let breath = Metrics.minimumGlowStrength
                + (1 - Metrics.minimumGlowStrength)
                    * sin(.pi * rawProgress)
            return attack
                * breath
                * Metrics.ordinaryGlowStrengthMultiplier
        }

        let tailProgress = (playbackTime - timing.endTime)
            / Self.glowTailDuration
        guard tailProgress < 1 else { return 0 }
        return (1 - smootherStep(tailProgress))
            * Metrics.minimumGlowStrength
            * Metrics.ordinaryGlowStrengthMultiplier
    }

    private func smootherStep(_ value: Double) -> Double {
        let progress = unitProgress(value)
        return progress * progress * progress
            * (progress * (progress * 6 - 15) + 10)
    }

    private func unitProgress(_ value: Double) -> Double {
        min(max(value, 0), 1)
    }

    private var effectiveTimingEffectsStrength: Double {
        guard appliesTimingEffects else { return 0 }
        return unitProgress(timingEffectsStrength)
    }
}

private extension LyricGlowTextRenderer {
    enum RunRevealPhase {
        case unplayed
        case straddling
        case revealed
    }

    struct PreparedTimedRun {
        let run: Text.Layout.Run
        let bounds: CGRect
        let rubyOffset: CGFloat
        let verticalLift: CGFloat
        let expansionScale: CGFloat
        let expansionOffset: CGSize
        let glowStrength: Double
        let phase: RunRevealPhase
    }

    struct RevealMask {
        let frontX: CGFloat
        let featherWidth: CGFloat
        let activePhraseEndTime: TimeInterval
        let gradient: Gradient
        let layoutDirection: LayoutDirection
    }

    struct RunVisualState {
        let liftProgress: Double
        let expansionScale: CGFloat
        let emphasis: LyricLongToneEmphasis.State
        let unplayedBlurRadius: CGFloat
        let glowStrength: Double
    }

    enum Metrics {
        static let displayPaddingMultiplier: CGFloat = 6
        static let unplayedBlurLeadDuration: TimeInterval = 2.4
        static let minimumUnplayedBlurFraction = 0.12
        static let glowAttackProgress = 0.24
        static let minimumGlowStrength = 0.82
        static let ordinaryGlowStrengthMultiplier = 0.55
        static let liftContinuationDuration: TimeInterval = 0.32
        static let outerGlowRadiusMultiplier: CGFloat = 1
        static let outerGlowOpacityMultiplier = 0.55
        static let innerGlowRadiusMultiplier: CGFloat = 0.35
        static let defaultHighlightGradientWidth: CGFloat = 0.7
        static let defaultHighlightGradientReduction: CGFloat = 0.65
        static let highlightGradientStopCount = 8
        static let minimumRevealFeatherWidth: CGFloat = 2
    }
}
