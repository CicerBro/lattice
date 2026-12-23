import SwiftUI

struct ThemeChoice: View {
    let theme: Theme
    let selected: Bool
    let select: () -> Void

    var body: some View {
        Button(action: select) {
            VStack(spacing: 8) {
                sample(dark: theme == .dark)
                    .overlay {
                        if theme == .system {
                            sample(dark: true).mask {
                                HStack(spacing: 0) { Color.clear; Color.black }
                            }
                        }
                    }
                    .clipShape(RoundedRectangle(cornerRadius: 8))
                    .overlay(RoundedRectangle(cornerRadius: 8).stroke(.primary.opacity(0.12)))
                    .padding(4)
                    .overlay(RoundedRectangle(cornerRadius: 12)
                        .stroke(selected ? Color.accentColor : .clear, lineWidth: 2))
                Text(theme.rawValue).fontWeight(selected ? .semibold : .regular)
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(theme.rawValue)
        .accessibilityAddTraits(selected ? .isSelected : [])
    }

    private func sample(dark: Bool) -> some View {
        ZStack {
            LinearGradient(colors: dark ? [.indigo, .purple, .pink] : [.cyan, .blue, .indigo],
                           startPoint: .bottomLeading, endPoint: .topTrailing)
            HStack(spacing: 0) {
                VStack(alignment: .leading, spacing: 4) {
                    HStack(spacing: 2) {
                        ForEach([Color.red, .yellow, .green], id: \.self) { color in
                            Circle().fill(color).frame(width: 4, height: 4)
                        }
                    }
                    Capsule().fill(.indigo).frame(height: 8)
                    Capsule().fill(.secondary.opacity(0.4)).frame(height: 4)
                    Capsule().fill(.secondary.opacity(0.4)).frame(height: 4)
                    Spacer(minLength: 0)
                }
                .padding(4).frame(width: 36).background(Ink.rail)
                VStack(alignment: .leading, spacing: 8) {
                    ForEach([Color.orange, .mint], id: \.self) { color in
                        HStack(spacing: 4) {
                            Circle().fill(color).frame(width: 12, height: 12)
                            VStack(alignment: .leading, spacing: 4) {
                                Capsule().fill(.primary.opacity(0.65)).frame(width: 24, height: 4)
                                Capsule().fill(.secondary.opacity(0.45)).frame(height: 4)
                            }
                        }
                    }
                }
                .padding(8).frame(maxHeight: .infinity).background(Ink.canvas)
            }
            .clipShape(RoundedRectangle(cornerRadius: 4))
            .shadow(color: .black.opacity(0.24), radius: 4, y: 2)
            .padding(12)
        }
        .frame(height: 80)
        .environment(\.colorScheme, dark ? .dark : .light)
        .accessibilityHidden(true)
    }
}
