import SwiftUI

@main
struct PicoRubyRunnerApp: App {
    @AppStorage(FontSize.key) private var fontSize: Double = FontSize.standard

    var body: some Scene {
        WindowGroup { ContentView() }
            // iPadOS and a Mac running the iPad app show these in the menu bar.
            .commands {
                CommandMenu("View") {
                    Button("Bigger Text") { fontSize = FontSize.clamp(fontSize + 2) }
                        .keyboardShortcut("+", modifiers: .command)
                    Button("Smaller Text") { fontSize = FontSize.clamp(fontSize - 2) }
                        .keyboardShortcut("-", modifiers: .command)
                    Button("Actual Size") { fontSize = FontSize.standard }
                        .keyboardShortcut("0", modifiers: .command)
                }
            }
    }
}

// Code text size, shared by the menu commands and the view through @AppStorage.
enum FontSize {
    static let key = "codeFontSize"
    static let standard = 15.0
    static func clamp(_ size: Double) -> Double { min(max(size, 10), 40) }
}
