import ActivityKit
import AppIntents
import SwiftUI
import UIKit
import WidgetKit

// MARK: - Live Activity (Lock Screen and Dynamic Island)

struct LyricsLiveActivityWidget: Widget {
    var body: some WidgetConfiguration {
        ActivityConfiguration(for: LyricsActivityAttributes.self) { context in
            // Lock Screen Live Activity banner — native Liquid Glass, fixed height while following the song.
            VStack(alignment: .leading, spacing: 8) {
                HStack(spacing: 8) {
                    miniVinylBadge(accent: context.state.accent.color, artworkKey: context.state.artworkKey, degrees: context.state.vinylDegrees, duration: context.state.spinDuration, size: 26)
                    Text(context.state.trackTitle.uppercased())
                        .font(.system(size: 11, weight: .bold))
                        .tracking(0.4)
                        .foregroundStyle(.white.opacity(0.85))
                        .lineLimit(1)
                    if !context.state.artist.isEmpty {
                        Text("– \(context.state.artist)")
                            .font(.system(size: 11, weight: .medium))
                            .foregroundStyle(.white.opacity(0.6))
                            .lineLimit(1)
                    }
                    Spacer(minLength: 0)
                    Image(systemName: context.state.isPlaying && !isOver(context) ? "waveform" : "pause.fill")
                        .font(.system(size: 11, weight: .semibold))
                        .foregroundStyle(.white.opacity(0.8))
                }

                // Resting (the app is asleep or closed): title and time only. The words go on in
                // the Lock Screen widget, which doesn't need the app.
                if !isResting(context) {
                    VStack(alignment: .leading, spacing: 4) {
                        ZStack(alignment: .topLeading) {
                            Text(headline(context))
                                .font(.system(size: 18, weight: .heavy))
                                .foregroundStyle(.white)
                                .multilineTextAlignment(.leading)
                                .lineLimit(2)
                                .minimumScaleFactor(0.72)
                                .frame(maxWidth: .infinity, alignment: .topLeading)
                                .id(headline(context))
                                .transition(.asymmetric(
                                    insertion: .move(edge: .bottom).combined(with: .opacity),
                                    removal: .move(edge: .top).combined(with: .opacity)
                                ))
                        }
                        .frame(maxWidth: .infinity, minHeight: 46, maxHeight: 46, alignment: .topLeading)
                        .clipped()
                        .animation(.easeOut(duration: 0.28), value: headline(context))

                        ZStack(alignment: .leading) {
                            Text(subline(context) ?? " ")
                                .font(.system(size: 12.5, weight: .medium))
                                .foregroundStyle(.white.opacity(subline(context) == nil ? 0 : 0.62))
                                .lineLimit(1)
                                .frame(maxWidth: .infinity, alignment: .leading)
                                .id(subline(context) ?? " ")
                                .transition(.asymmetric(
                                    insertion: .move(edge: .bottom).combined(with: .opacity),
                                    removal: .move(edge: .top).combined(with: .opacity)
                                ))
                        }
                        .frame(maxWidth: .infinity, minHeight: 16, maxHeight: 16, alignment: .leading)
                        .clipped()
                        .animation(.easeOut(duration: 0.28), value: subline(context))
                    }
                }

                progressBar(context.state)
            }
            .padding(.horizontal, 18)
            .padding(.vertical, 14)
            .activityBackgroundTint(.clear)
            .activitySystemActionForegroundColor(.white)
            .widgetURL(WidgetSnapshotStore.deepLinkURL)
        } dynamicIsland: { context in
            DynamicIsland {
                DynamicIslandExpandedRegion(.leading) {
                    miniVinylBadge(accent: context.state.accent.color, artworkKey: context.state.artworkKey, degrees: context.state.vinylDegrees, duration: context.state.spinDuration, size: 32)
                        .padding(.leading, 4)
                }
                DynamicIslandExpandedRegion(.trailing) {
                    Text(context.state.sourceName)
                        .font(.caption2.weight(.semibold))
                        .foregroundStyle(.white.opacity(0.65))
                        .padding(.trailing, 4)
                }
                DynamicIslandExpandedRegion(.center) {
                    Text(context.state.trackTitle)
                        .font(.caption.weight(.bold))
                        .foregroundStyle(.white.opacity(0.85))
                        .lineLimit(1)
                }
                DynamicIslandExpandedRegion(.bottom) {
                    VStack(alignment: .leading, spacing: 4) {
                        ZStack(alignment: .topLeading) {
                            Text(headline(context))
                                .font(.system(size: 17, weight: .heavy))
                                .foregroundStyle(.white)
                                .multilineTextAlignment(.leading)
                                .lineLimit(2)
                                .minimumScaleFactor(0.72)
                                .frame(maxWidth: .infinity, alignment: .topLeading)
                                .id(headline(context))
                                .transition(.asymmetric(
                                    insertion: .move(edge: .bottom).combined(with: .opacity),
                                    removal: .move(edge: .top).combined(with: .opacity)
                                ))
                        }
                        .frame(maxWidth: .infinity, minHeight: 44, maxHeight: 44, alignment: .topLeading)
                        .clipped()
                        .animation(.easeOut(duration: 0.28), value: headline(context))

                        ZStack(alignment: .leading) {
                            Text(subline(context) ?? " ")
                                .font(.system(size: 12, weight: .medium))
                                .foregroundStyle(.white.opacity(subline(context) == nil ? 0 : 0.58))
                                .lineLimit(1)
                                .frame(maxWidth: .infinity, alignment: .leading)
                                .id(subline(context) ?? " ")
                                .transition(.opacity)
                        }
                        .frame(maxWidth: .infinity, minHeight: 16, maxHeight: 16, alignment: .leading)
                        .clipped()
                        .animation(.easeOut(duration: 0.28), value: subline(context))

                        progressBar(context.state)
                            .padding(.top, 2)
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(.horizontal, 8)
                    .padding(.bottom, 4)
                }
            } compactLeading: {
                miniVinylBadge(accent: context.state.accent.color, artworkKey: context.state.artworkKey, degrees: context.state.vinylDegrees, duration: context.state.spinDuration, size: 24)
            } compactTrailing: {
                Image(systemName: context.state.isPlaying && !isOver(context) ? "waveform" : "pause.fill")
                    .font(.system(size: 12, weight: .semibold))
                    .foregroundStyle(.white.opacity(0.85))  // the cover's colour can be too dark on black
            } minimal: {
                miniVinylBadge(accent: context.state.accent.color, artworkKey: context.state.artworkKey, degrees: context.state.vinylDegrees, duration: context.state.spinDuration, size: 20)
            }
            .widgetURL(WidgetSnapshotStore.deepLinkURL)
        }
    }

    /// The app isn't following the song any more: an old line would be wrong.
    private func isResting(_ context: ActivityViewContext<LyricsActivityAttributes>) -> Bool {
        context.state.isResting == true || (context.isStale && context.state.isPlaying)
    }

    /// The song shown while the app sleeps has run out.
    private func isOver(_ context: ActivityViewContext<LyricsActivityAttributes>) -> Bool {
        context.state.isResting == true && context.isStale
    }

    private func headline(_ context: ActivityViewContext<LyricsActivityAttributes>) -> String {
        isResting(context) ? context.state.trackTitle : context.state.currentLine
    }

    private func subline(_ context: ActivityViewContext<LyricsActivityAttributes>) -> String? {
        if isOver(context) { return "Song ended" }
        guard isResting(context) else { return context.state.nextLine }
        return context.state.artist.isEmpty ? nil : context.state.artist
    }

    /// While playing it moves on its own, even with the app asleep.
    @ViewBuilder
    private func progressBar(_ state: LyricsActivityAttributes.ContentState) -> some View {
        if let start = state.songStart, let end = state.songEnd, start < end {
            ProgressView(timerInterval: start...end, countsDown: false, label: {}, currentValueLabel: {})
                .progressViewStyle(.linear)
                .tint(.white)
                .frame(height: 4)
        } else {
            ProgressView(value: min(max(state.progress, 0), 1))
                .progressViewStyle(.linear)
                .tint(.white)
                .frame(height: 4)
        }
    }

    @ViewBuilder
    private func miniVinylBadge(accent: Color, artworkKey: String, degrees: Double, duration: Double, size: CGFloat) -> some View {
        let labelSize = size * 0.76
        ZStack {
            Circle()
                .fill(Color(red: 0.08, green: 0.08, blue: 0.09))
                .overlay(Circle().strokeBorder(.white.opacity(0.22), lineWidth: 0.8))

            if !artworkKey.isEmpty,
               let data = WidgetSnapshotStore.loadLiveActivityArtwork(),
               let image = UIImage(data: data) {
                Image(uiImage: image)
                    .resizable()
                    .scaledToFill()
                    .frame(width: labelSize, height: labelSize)
                    .clipShape(Circle())
            } else {
                Circle()
                    .fill(accent)
                    .frame(width: labelSize, height: labelSize)
            }

            Circle()
                .fill(Color(red: 0.08, green: 0.08, blue: 0.09))
                .frame(width: size * 0.16, height: size * 0.16)
        }
        .frame(width: size, height: size)
        .rotationEffect(.degrees(degrees))
        .animation(duration > 0 ? .linear(duration: duration + 0.08) : nil, value: degrees)
    }
}
