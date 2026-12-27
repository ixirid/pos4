import SwiftUI

enum Theme {
    static let colors: [Color] = [
        Color(red: 0.36, green: 0.34, blue: 0.90), Color(red: 0.95, green: 0.45, blue: 0.20),
        Color(red: 0.05, green: 0.62, blue: 0.48), Color(red: 0.90, green: 0.24, blue: 0.45),
        Color(red: 0.08, green: 0.52, blue: 0.90), Color(red: 0.58, green: 0.30, blue: 0.80),
        Color(red: 0.80, green: 0.60, blue: 0.05), Color(red: 0.25, green: 0.30, blue: 0.38)]
    static func color(_ i: Int) -> Color { colors[((i % colors.count) + colors.count) % colors.count] }
}

struct PrimaryButton: ButtonStyle {
    @Environment(\.isEnabled) private var enabled
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(.headline)
            .foregroundStyle(.white)
            .frame(maxWidth: .infinity, minHeight: 46)
            .background(Color.accentColor, in: RoundedRectangle(cornerRadius: 16, style: .continuous))
            .opacity(enabled ? 1 : 0.4)
            .scaleEffect(configuration.isPressed ? 0.97 : 1)
            .animation(.easeOut(duration: 0.12), value: configuration.isPressed)
    }
}

struct Chip: View {
    let title: String
    let selected: Bool
    let action: () -> Void
    var body: some View {
        Button(action: action) {
            Text(title).font(.subheadline.weight(.semibold))
                .padding(.horizontal, 12).padding(.vertical, 6)
                .background(selected ? Color.accentColor : Color(.secondarySystemGroupedBackground),
                            in: Capsule())
                .foregroundStyle(selected ? .white : .primary)
        }.buttonStyle(.plain)
    }
}

struct ItemArt: View {
    @EnvironmentObject var store: Store
    let item: Item
    var body: some View {
        Color.clear.overlay {
            if let img = store.image(item.imageName) {
                Image(uiImage: img).resizable().scaledToFill()
            } else {
                ZStack {
                    LinearGradient(colors: [Theme.color(item.color).opacity(0.75), Theme.color(item.color)],
                                   startPoint: .topLeading, endPoint: .bottomTrailing)
                    Text(item.name.prefix(2).uppercased())
                        .font(.system(.title2, design: .rounded).bold()).foregroundStyle(.white)
                }
            }
        }.clipped()
    }
}

struct DecimalField: View {
    let title: String
    @Binding var value: Decimal
    @State private var text = ""

    init(title: String, value: Binding<Decimal>) {
        self.title = title
        _value = value
    }
    var body: some View {
        InfoRow(title) {
            TextField("0", text: $text)
                .keyboardType(.decimalPad)
                .multilineTextAlignment(.trailing)
                .onAppear { text = value == 0 ? "" : value.plain }
                .onChange(of: text) { new in value = .parse(new) }
        }
    }
}

struct ColorDots: View {
    @Binding var selection: Int
    var body: some View {
        HStack {
            ForEach(Theme.colors.indices, id: \.self) { i in
                Circle().fill(Theme.colors[i]).frame(width: 30, height: 30)
                    .overlay { if selection == i { Image(systemName: "checkmark").font(.caption.bold()).foregroundStyle(.white) } }
                    .onTapGesture { selection = i }
                    .frame(maxWidth: .infinity)
            }
        }
    }
}
