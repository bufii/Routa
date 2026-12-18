import SwiftUI

@main
struct XM5App: App {
    @StateObject private var model = Model()

    var body: some Scene {
        MenuBarExtra {
            Panel(model: model)
        } label: {
            Image(systemName: model.menuIcon).accessibilityLabel("Routa")
        }
        .menuBarExtraStyle(.window)
    }
}
