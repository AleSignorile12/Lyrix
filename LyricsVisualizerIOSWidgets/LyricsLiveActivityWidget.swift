import ActivityKit
import AppIntents
import SwiftUI
import UIKit
import WidgetKit

// MARK: - Live Activity (Lock Screen and Dynamic Island)

struct LyricsLiveActivityWidget: Widget {
    var body: some WidgetConfiguration {
        ActivityConfiguration(for: LyricsActivityAttributes.self) { context in
            // Lock Screen Live Activity banner — native Liquid Glass + fixed height (never jumps).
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
                    Image(systemName: context.state.isPlaying ? "waveform" : "pause.fill")
                        .font(.system(size: 11, weight: .semibold))
                        .foregroundStyle(.white.opacity(0.8))
                }

                VStack(alignment: .leading, spacing: 4) {
                    ZStack(alignment: .topLeading) {
                        Text(context.state.currentLine)
                            .font(.system(size: 18, weight: .heavy))
                            .foregroundStyle(.white)
                            .multilineTextAlignment(.leading)
                            .lineLimit(2)
                            .minimumScaleFactor(0.72)
                            .frame(maxWidth: .infinity, alignment: .topLeading)
                            .id(context.state.currentLine)
                            .transition(.asymmetric(
                                insertion: .move(edge: .bottom).combined(with: .opacity),
                                removal: .move(edge: .top).combined(with: .opacity)
                            ))
                    }
                    .frame(maxWidth: .infinity, minHeight: 46, maxHeight: 46, alignment: .topLeading)
                    .clipped()
                    .animation(.easeOut(duration: 0.28), value: context.state.currentLine)

                    ZStack(alignment: .leading) {
                        Text(context.state.nextLine ?? " ")
                            .font(.system(size: 12.5, weight: .medium))
                            .foregroundStyle(.white.opacity(context.state.nextLine == nil ? 0 : 0.62))
                            .lineLimit(1)
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .id(context.state.nextLine ?? " ")
                            .transition(.asymmetric(
                                insertion: .move(edge: .bottom).combined(with: .opacity),
                                removal: .move(edge: .top).combined(with: .opacity)
                            ))
                    }
                    .frame(maxWidth: .infinity, minHeight: 16, maxHeight: 16, alignment: .leading)
                    .clipped()
                    .animation(.easeOut(duration: 0.28), value: context.state.nextLine)
                }

                GeometryReader { geo in
                    ZStack(alignment: .leading) {
                        Capsule().fill(.white.opacity(0.22))
                        Capsule().fill(.white.opacity(0.92))
                            .frame(width: max(3, geo.size.width * min(max(context.state.progress, 0), 1)))
                    }
                }
                .frame(height: 3)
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
                            Text(context.state.currentLine)
                                .font(.system(size: 17, weight: .heavy))
                                .foregroundStyle(.white)
                                .multilineTextAlignment(.leading)
                                .lineLimit(2)
                                .minimumScaleFactor(0.72)
                                .frame(maxWidth: .infinity, alignment: .topLeading)
                                .id(context.state.currentLine)
                                .transition(.asymmetric(
                                    insertion: .move(edge: .bottom).combined(with: .opacity),
                                    removal: .move(edge: .top).combined(with: .opacity)
                                ))
                        }
                        .frame(maxWidth: .infinity, minHeight: 44, maxHeight: 44, alignment: .topLeading)
                        .clipped()
                        .animation(.easeOut(duration: 0.28), value: context.state.currentLine)

                        ZStack(alignment: .leading) {
                            Text(context.state.nextLine ?? " ")
                                .font(.system(size: 12, weight: .medium))
                                .foregroundStyle(.white.opacity(context.state.nextLine == nil ? 0 : 0.58))
                                .lineLimit(1)
                                .frame(maxWidth: .infinity, alignment: .leading)
                                .id(context.state.nextLine ?? " ")
                                .transition(.opacity)
                        }
                        .frame(maxWidth: .infinity, minHeight: 16, maxHeight: 16, alignment: .leading)
                        .clipped()
                        .animation(.easeOut(duration: 0.28), value: context.state.nextLine)

                        GeometryReader { geo in
                            ZStack(alignment: .leading) {
                                Capsule().fill(.white.opacity(0.2))
                                Capsule().fill(.white.opacity(0.9))
                                    .frame(width: max(3, geo.size.width * min(max(context.state.progress, 0), 1)))
                            }
                        }
                        .frame(height: 3)
                        .padding(.top, 2)
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(.horizontal, 4)
                }
            } compactLeading: {
                miniVinylBadge(accent: context.state.accent.color, artworkKey: context.state.artworkKey, degrees: context.state.vinylDegrees, duration: context.state.spinDuration, size: 22)
            } compactTrailing: {
                Image(systemName: context.state.isPlaying ? "waveform" : "pause.fill")
                    .font(.system(size: 12, weight: .semibold))
                    .foregroundStyle(context.state.accent.color)
            } minimal: {
                miniVinylBadge(accent: context.state.accent.color, artworkKey: context.state.artworkKey, degrees: context.state.vinylDegrees, duration: context.state.spinDuration, size: 20)
            }
            .widgetURL(WidgetSnapshotStore.deepLinkURL)
        }
    }

    @ViewBuilder
    private func miniVinylBadge(accent: Color, artworkKey: String, degrees: Double, duration: Double, size: CGFloat) -> some View {
        let labelSize = size * 0.64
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
