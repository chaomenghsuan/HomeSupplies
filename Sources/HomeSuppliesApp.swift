import SwiftUI
import SwiftData

@main
struct HomeSuppliesApp: App {
    var body: some Scene {
        WindowGroup {
            ContentView()
        }
        .modelContainer(for: [Supply.self, UnitOption.self])
    }
}
