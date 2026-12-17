import SwiftUI

extension View {
    /// Open Lyrics File… (⌘O), dropping an .lrc file, and the Choose Other Lyrics picker,
    /// for any window that shows the song (Plan B, offline). Only one window presents
    /// the panels (`presentsPanels`), or both would open at once.
    func lyricsFileSupport(model: PlayerModel, lyrics: LyricsStore, presentsPanels: Bool = true) -> some View {
        modifier(LyricsFileSupport(model: model, lyrics: lyrics, presentsPanels: presentsPanels))
    }
}

private struct LyricsFileSupport: ViewModifier {
    let model: PlayerModel
    let lyrics: LyricsStore
    let presentsPanels: Bool
    @State private var fileProblem: String?

    func body(content: Content) -> some View {
        content
            // Dropping grants sandbox access to that file, so no extra entitlement is needed.
            .dropDestination(for: URL.self) { urls, _ in
                guard model.track != nil, let url = urls.first else { return false }
                open(url)
                return true
            }
            // Read-only access to the chosen file only.
            .fileImporter(isPresented: presentsPanels ? Bindable(lyrics).isChoosingFile : .constant(false),
                          allowedContentTypes: LyricsFile.types) { result in
                if case .success(let url) = result { open(url) }
            }
            .sheet(isPresented: presentsPanels ? Bindable(lyrics).isChoosingCandidate : .constant(false)) {
                LyricsPicker(lyrics: lyrics)
            }
            .alert("Can't use this file", isPresented: Binding(
                get: { fileProblem != nil }, set: { if !$0 { fileProblem = nil } })
            ) {
                Button("OK") {}
            } message: {
                Text(fileProblem ?? "")
            }
    }

    private func open(_ url: URL) {
        guard let track = model.track else { return }
        Task { fileProblem = await lyrics.openLyricsFile(url, for: track) }
    }
}
