import SwiftUI

/// "Choose Other Lyrics…" (risk B3): every LRCLIB result for this song, closest
/// length first. The pick replaces the automatic match and is remembered.
struct LyricsPicker: View {
    let lyrics: LyricsStore

    private enum Phase { case loading, loaded([LyricsCandidate]), failed(String) }
    @State private var phase = Phase.loading
    @State private var selection: LyricsCandidate.ID?
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("Choose Other Lyrics").font(.headline)
            if let query = lyrics.currentQuery {
                Text("Versions on LRCLIB for “\(query.title)” by \(query.artist), which is \(Self.time(query.duration)) long. Pick one whose length is close to it.")
                    .font(.callout)
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
            content
                .frame(minHeight: 240)
            HStack {
                Spacer()
                Button("Cancel", role: .cancel) { dismiss() }
                    .keyboardShortcut(.cancelAction)
                Button("Use These Lyrics") { use(selection) }
                    .keyboardShortcut(.defaultAction)
                    .disabled(selection == nil)
            }
        }
        .padding(20)
        .frame(width: 560)
        .task { await load() }
    }

    @ViewBuilder
    private var content: some View {
        switch phase {
        case .loading:
            ProgressView("Searching LRCLIB…").frame(maxWidth: .infinity, maxHeight: .infinity)
        case .failed(let message):
            ContentUnavailableView("Couldn't search LRCLIB", systemImage: "wifi.exclamationmark",
                                   description: Text(message))
        case .loaded(let candidates) where candidates.isEmpty:
            ContentUnavailableView("No other lyrics found", systemImage: "text.page.slash",
                                   description: Text("You can still open your own .lrc file with File → Open Lyrics File…."))
        case .loaded(let candidates):
            List(candidates, selection: $selection) { candidate in
                row(candidate)
                    .tag(candidate.id)
                    .contentShape(.rect)
                    .onTapGesture(count: 2) { use(candidate.id) }
            }
        }
    }

    private func row(_ candidate: LyricsCandidate) -> some View {
        let difference = candidate.duration - (lyrics.currentQuery?.duration ?? 0)
        return HStack(alignment: .firstTextBaseline) {
            VStack(alignment: .leading, spacing: 2) {
                Text(candidate.title).fontWeight(.medium)
                Text([candidate.artist, candidate.album].filter { !$0.isEmpty }.joined(separator: " · "))
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
            Spacer()
            VStack(alignment: .trailing, spacing: 2) {
                Text(kind(candidate)).font(.caption).fontWeight(.medium)
                Text("\(Self.time(candidate.duration)) (\(Self.signed(difference)))")
                    .font(.caption)
                    .monospacedDigit()
                    .foregroundStyle(abs(difference) <= LRCLIBClient.durationTolerance ? .primary : .secondary)
            }
        }
        .accessibilityElement(children: .combine)
    }

    private func kind(_ candidate: LyricsCandidate) -> String {
        if candidate.isSynced { return "Synced" }
        if candidate.instrumental { return "Instrumental" }
        return candidate.plainLyrics == nil ? "No lyrics" : "Not synced"
    }

    private func load() async {
        do {
            let candidates = try await lyrics.candidates()
            phase = .loaded(candidates)
            selection = candidates.first?.id
        } catch {
            phase = .failed(error.retryAfter != nil || error == .rateLimited(retryAfter: nil) ? "LRCLIB is busy. Try again in a minute." : "Check your internet connection and try again.")
        }
    }

    private func use(_ id: LyricsCandidate.ID?) {
        guard case .loaded(let candidates) = phase,
              let candidate = candidates.first(where: { $0.id == id }) else { return }
        Task {
            await lyrics.choose(candidate)
            dismiss()
        }
    }

    static func time(_ seconds: Double) -> String {
        let total = Int(seconds.rounded())
        return String(format: "%d:%02d", total / 60, total % 60)
    }

    static func signed(_ seconds: Double) -> String {
        abs(seconds) < 0.5 ? "same length" : String(format: "%+.1f s", seconds)
    }
}
