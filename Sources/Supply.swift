import Foundation
import SwiftData

/// One kind of home supply we track, e.g. "dish soap", counted in some unit.
@Model
final class Supply {
    var name: String
    var quantity: Int
    /// The unit we count this supply in, e.g. "box", "bottle", "bag".
    var unit: String
    var createdAt: Date

    init(name: String, quantity: Int = 0, unit: String = "unit") {
        self.name = name
        self.quantity = quantity
        self.unit = unit
        self.createdAt = Date()
    }
}
