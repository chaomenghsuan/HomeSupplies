import Foundation
import SwiftData

/// A reusable unit of measure the user can pick when adding a supply,
/// e.g. "box", "bottle", "bag". Persisted so the dropdown remembers them.
@Model
final class UnitOption {
    @Attribute(.unique) var name: String

    init(name: String) {
        self.name = name
    }
}
