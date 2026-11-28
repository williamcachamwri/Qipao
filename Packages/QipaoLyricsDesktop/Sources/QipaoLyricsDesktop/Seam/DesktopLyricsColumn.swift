import QipaoLyrics
import SwiftUI

/// The one public door into the copied desktop column.
///
/// Owns a stable `@State` `DesktopAppModel` instance so `@Environment(DesktopAppModel.self)` identity
/// never changes across parent re-renders or progress updates, keeping `DesktopLyricsScrollView` and
/// `DesktopLyricLineView` animations completely uninterrupted at 120Hz.
public struct DesktopLyricsColumn: View {
    private let compact: Bool
    private let allowsLyricBlur: Bool
    private let isActive: Bool
    private let isPresented: Bool
    private let keepsPlaybackFocusSynchronized: Bool
    private let focusLift: CGFloat
    private let initialFocusID: LyricLine.ID?
    private let store: PlayerStore
    private let words: DesktopLyricsModel
    private let settings: AppSettings

    @State private var appModel: DesktopAppModel

    public init(compact: Bool,
                allowsLyricBlur: Bool,
                isActive: Bool,
                isPresented: Bool = true,
                keepsPlaybackFocusSynchronized: Bool = false,
                focusLift: CGFloat = 0,
                initialFocusID: LyricLine.ID? = nil,
                player: PlayerStore,
                lyrics: DesktopLyricsModel,
                settings: AppSettings) {
        self.compact = compact
        self.allowsLyricBlur = allowsLyricBlur
        self.isActive = isActive
        self.isPresented = isPresented
        self.keepsPlaybackFocusSynchronized = keepsPlaybackFocusSynchronized
        self.focusLift = focusLift
        self.initialFocusID = initialFocusID
        self.store = player
        self.words = lyrics
        self.settings = settings

        let model = DesktopAppModel(player: player, lyrics: lyrics, settings: settings)
        model.currentLyricsFocusID = initialFocusID
        _appModel = State(initialValue: model)
    }

    public var body: some View {
        DesktopPlaybackPositionedLyricsView(compact: compact,
                                            allowsLyricBlur: allowsLyricBlur,
                                            isActive: isActive,
                                            isPresented: isPresented,
                                            keepsPlaybackFocusSynchronized: keepsPlaybackFocusSynchronized,
                                            focusLift: focusLift)
            .environment(store)
            .environment(settings)
            .environment(appModel)
            .onChange(of: initialFocusID) { _, newFocusID in
                appModel.currentLyricsFocusID = newFocusID
            }
    }
}
