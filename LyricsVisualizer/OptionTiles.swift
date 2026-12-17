import SwiftUI

/// A choice shown as a small picture with its name under it, in a grid: how System Settings
/// shows wallpapers. The chosen one gets a ring; in a multiple choice, a tick.
struct OptionTile<Picture: View>: View {
    let title: String
    let isSelected: Bool
    /// Ticked in a multiple choice (the shuffle); nil when it's a single choice.
    var isTicked: Bool?
    let action: () -> Void
    @ViewBuilder let picture: Picture

    private static var shape: RoundedRectangle { RoundedRectangle(cornerRadius: 8, style: .continuous) }

    var body: some View {
        Button(action: action) {
            VStack(spacing: 5) {
                picture
                    .frame(maxWidth: .infinity)
                    .frame(height: 52)
                    .clipShape(Self.shape)
                    .overlay { Self.shape.strokeBorder(.separator, lineWidth: 0.5) }
                    .overlay {
                        if isSelected {
                            RoundedRectangle(cornerRadius: 10, style: .continuous)
                                .strokeBorder(Color.accentColor, lineWidth: 2.5)
                                .padding(-3.5)
                        }
                    }
                    .overlay(alignment: .topTrailing) {
                        if let isTicked {
                            Image(systemName: isTicked ? "checkmark.circle.fill" : "circle")
                                .font(.system(size: 14, weight: .semibold))
                                .foregroundStyle(isTicked ? Color.white : Color.white.opacity(0.7),
                                                 isTicked ? Color.accentColor : Color.clear)
                                .shadow(color: .black.opacity(0.4), radius: 2)
                                .padding(5)
                        }
                    }
                Text(title)
                    .font(.caption)
                    .fontWeight(isSelected ? .semibold : .regular)
                    .lineLimit(1)
                    .minimumScaleFactor(0.8)
            }
            .padding(.top, 4)  // room for the ring
            .contentShape(.rect)
        }
        .buttonStyle(PressableStyle())
        .accessibilityLabel(title)
        .accessibilityAddTraits(isSelected || isTicked == true ? .isSelected : [])
    }
}

/// Three tiles a row, the width of a settings column.
struct OptionGrid<Content: View>: View {
    @ViewBuilder let content: Content

    var body: some View {
        LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 12), count: 3), spacing: 12) {
            content
        }
        .padding(.vertical, 4)
    }
}

/// Every typeface as a tile, each showing itself.
struct TypefaceGrid: View {
    @Binding var selection: Typeface

    var body: some View {
        OptionGrid {
            ForEach(Typeface.allCases) { face in
                OptionTile(title: face.title, isSelected: selection == face, action: { selection = face }) {
                    ZStack {
                        Rectangle().fill(.quaternary)
                        Text(face.isCaps ? "AG" : "Ag")
                            .font(face.font(size: 26))
                            .foregroundStyle(.primary)
                    }
                }
            }
        }
    }
}
