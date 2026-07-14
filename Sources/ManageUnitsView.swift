import SwiftUI
import SwiftData

/// Lets the user view saved units, add a new one, or swipe to delete.
struct ManageUnitsView: View {
    @Environment(\.modelContext) private var context
    @Environment(\.dismiss) private var dismiss
    @Query(sort: \UnitOption.name) private var units: [UnitOption]

    @State private var newUnit = ""

    var body: some View {
        NavigationStack {
            List {
                Section("Add a unit") {
                    HStack {
                        TextField("e.g. tube", text: $newUnit)
                        Button("Add") { addUnit() }
                            .disabled(!canAdd)
                    }
                }
                Section("Saved units") {
                    if units.isEmpty {
                        Text("No units yet.")
                            .foregroundStyle(.secondary)
                    } else {
                        ForEach(units) { unit in
                            Text(unit.name)
                                .swipeActions(edge: .trailing) {
                                    Button(role: .destructive) {
                                        context.delete(unit)
                                    } label: {
                                        Label("Delete", systemImage: "trash")
                                    }
                                }
                        }
                    }
                }
            }
            .navigationTitle("Manage Units")
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("Done") { dismiss() }
                }
            }
        }
    }

    private var canAdd: Bool {
        let trimmed = newUnit.trimmingCharacters(in: .whitespaces)
        guard !trimmed.isEmpty else { return false }
        return !units.contains { $0.name.caseInsensitiveCompare(trimmed) == .orderedSame }
    }

    private func addUnit() {
        let trimmed = newUnit.trimmingCharacters(in: .whitespaces)
        guard canAdd else { return }
        context.insert(UnitOption(name: trimmed))
        newUnit = ""
    }
}
