import SwiftUI

/// The artwork, or a flat colour with a note when there is none.
struct ArtworkView: View {
    let image: NSImage?
    let color: Color?
    let size: CGFloat
    var radius: CGFloat = 6

    var body: some View {
        let shape = RoundedRectangle(cornerRadius: radius, style: .continuous)
        Group {
            if let image {
                Image(nsImage: image).resizable().interpolation(.high).scaledToFill()
            } else {
                Rectangle().fill(color ?? .secondary.opacity(0.3))
                    .overlay {
                        Image(systemName: "music.note")
                            .font(.system(size: size * 0.36, weight: .medium))
                            .foregroundStyle(.white.opacity(0.9))
                    }
            }
        }
        .frame(width: size, height: size)
        .clipShape(shape)
        .overlay { shape.strokeBorder(.separator, lineWidth: 0.5) }
        .accessibilityHidden(true)
    }
}
