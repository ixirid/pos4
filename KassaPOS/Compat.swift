import SwiftUI

// Замены компонентов iOS 16/17, чтобы работало на iOS 15
struct NavStack<Content: View>: View {
    @ViewBuilder var content: () -> Content
    var body: some View { NavigationView(content: content).navigationViewStyle(.stack) }
}

struct InfoRow<Content: View>: View {
    let title: String
    let content: Content
    init(_ title: String, @ViewBuilder content: () -> Content) {
        self.title = title
        self.content = content()
    }
    var body: some View {
        HStack { Text(title); Spacer(minLength: 8); content }
    }
}

extension InfoRow where Content == Text {
    init(_ title: String, value: String) {
        self.init(title) { Text(value).foregroundColor(.secondary) }
    }
}

struct EmptyState: View {
    let title: String
    let icon: String
    var body: some View {
        VStack(spacing: 10) {
            Image(systemName: icon).font(.system(size: 40))
            Text(title).font(.headline)
        }
        .foregroundColor(.secondary)
        .frame(maxWidth: .infinity).padding(.top, 60)
    }
}

struct IconButton: View {
    let title: String
    let icon: String
    let action: () -> Void
    init(_ title: String, _ icon: String, action: @escaping () -> Void) {
        self.title = title
        self.icon = icon
        self.action = action
    }
    var body: some View { Button(action: action) { Label(title, systemImage: icon) } }
}

enum Share {
    static func present(_ url: URL) {
        let scene = UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }.first
        var top = scene?.windows.first { $0.isKeyWindow }?.rootViewController
        while let next = top?.presentedViewController { top = next }
        top?.present(UIActivityViewController(activityItems: [url], applicationActivities: nil), animated: true)
    }
}
