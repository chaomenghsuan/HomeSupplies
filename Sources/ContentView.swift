import SwiftUI
import SwiftData

struct ContentView: View {
    @Environment(\.modelContext) private var context
    @Query(sort: \Supply.name) private var supplies: [Supply]
    @Query private var units: [UnitOption]

    @State private var speech = SpeechRecognizer()
    private let parser: CommandParsing = RuleBasedParser()

    // Sheets
    @State private var showingAdd = false
    @State private var showingUnits = false
    @State private var prefillName = ""
    @State private var prefillQuantity = 1
    @State private var prefillUnit = "box"

    // Dialogs
    @State private var showingAdjust = false
    @State private var adjustTarget: Supply?
    @State private var adjustText = ""

    @State private var showingRemove = false
    @State private var removeTarget: Supply?

    @State private var showingMessage = false
    @State private var messageTitle = ""
    @State private var messageBody = ""

    // Mic hold state
    @State private var holdActive = false

    var body: some View {
        NavigationStack {
            Group {
                if supplies.isEmpty {
                    ContentUnavailableView(
                        "No supplies yet",
                        systemImage: "shippingbox",
                        description: Text("Tap + to add, or hold the mic and say \u{201C}add one dish soap\u{201D}.")
                    )
                } else {
                    List {
                        ForEach(supplies) { supply in
                            SupplyRow(supply: supply)
                                .swipeActions(edge: .trailing) {
                                    Button(role: .destructive) {
                                        context.delete(supply)
                                    } label: {
                                        Label("Delete", systemImage: "trash")
                                    }
                                }
                        }
                    }
                }
            }
            .navigationTitle("Home Supplies")
            .toolbar {
                ToolbarItem(placement: .topBarLeading) {
                    Menu {
                        Button {
                            showingUnits = true
                        } label: {
                            Label("Manage Units", systemImage: "ruler")
                        }
                    } label: {
                        Image(systemName: "ellipsis.circle")
                    }
                }
                ToolbarItem(placement: .topBarTrailing) {
                    Button {
                        presentAdd(name: "", quantity: 1, unit: "box")
                    } label: {
                        Image(systemName: "plus")
                    }
                }
            }
            .overlay(alignment: .bottom) { micArea }
            .sheet(isPresented: $showingAdd) {
                AddSupplyView(initialName: prefillName,
                              initialQuantity: prefillQuantity,
                              initialUnit: prefillUnit)
            }
            .sheet(isPresented: $showingUnits) {
                ManageUnitsView()
            }
            .alert("Adjust \u{201C}\(adjustTarget?.name ?? "")\u{201D} to", isPresented: $showingAdjust) {
                TextField("Quantity", text: $adjustText)
                    .keyboardType(.numberPad)
                Button("Cancel", role: .cancel) { }
                Button("Yes") {
                    if let s = adjustTarget, let v = Int(adjustText) {
                        s.quantity = max(0, v)
                    }
                }
            } message: {
                Text("Edit the number if it misheard you.")
            }
            .alert("Remove entry: \u{201C}\(removeTarget?.name ?? "")\u{201D}?", isPresented: $showingRemove) {
                Button("Cancel", role: .cancel) { }
                Button("Yes", role: .destructive) {
                    if let s = removeTarget { context.delete(s) }
                }
            }
            .alert(messageTitle, isPresented: $showingMessage) {
                Button("OK", role: .cancel) { }
            } message: {
                Text(messageBody)
            }
        }
        .task { seedDefaultUnitsIfNeeded() }
    }

    // MARK: - Mic UI

    private var micArea: some View {
        VStack(spacing: 10) {
            if speech.isListening {
                Text(speech.transcript.isEmpty ? "Listening\u{2026}" : speech.transcript)
                    .font(.callout)
                    .padding(.horizontal, 16)
                    .padding(.vertical, 10)
                    .background(.ultraThinMaterial, in: Capsule())
                    .transition(.opacity)
            }
            Image(systemName: speech.isListening ? "mic.fill" : "mic")
                .font(.title)
                .foregroundStyle(.white)
                .frame(width: 72, height: 72)
                .background(speech.isListening ? Color.red : Color.accentColor, in: Circle())
                .scaleEffect(speech.isListening ? 1.12 : 1.0)
                .shadow(radius: 4)
                .gesture(
                    DragGesture(minimumDistance: 0)
                        .onChanged { _ in beginHold() }
                        .onEnded { _ in endHold() }
                )
                .accessibilityLabel("Hold to speak a command")
        }
        .animation(.easeInOut(duration: 0.15), value: speech.isListening)
        .padding(.bottom, 28)
    }

    // MARK: - Mic flow

    private func beginHold() {
        guard !holdActive else { return }
        holdActive = true
        Task {
            let ok = await speech.ensureAuthorized()
            guard ok else {
                holdActive = false
                showMessage("Permission needed",
                            "Enable Microphone and Speech Recognition for HomeSupplies in Settings.")
                return
            }
            // If the user already let go before auth returned, don't start.
            guard holdActive else { return }
            do { try speech.startListening() }
            catch {
                holdActive = false
                showMessage("Couldn't start listening", error.localizedDescription)
            }
        }
    }

    private func endHold() {
        guard holdActive else { return }
        holdActive = false
        speech.stopListening()
        Task {
            // Give the recognizer a beat to emit its final transcript.
            try? await Task.sleep(for: .milliseconds(350))
            let text = speech.transcript.trimmingCharacters(in: .whitespaces)
            guard !text.isEmpty else {
                showMessage("Didn't hear anything",
                            "Hold the mic and speak, e.g. \u{201C}add one dish soap\u{201D}.")
                return
            }
            let command = await parser.parse(text, knownUnits: units.map(\.name))
            route(command, transcript: text)
        }
    }

    // MARK: - Routing (decides add-new vs adjust vs remove by existence)

    private func route(_ command: ParsedCommand, transcript: String) {
        switch command.operation {
        case .explicitNew:
            presentAdd(name: command.name, quantity: command.quantity, unit: command.unit ?? "box")

        case .delete:
            if let s = findSupply(named: command.name) {
                removeTarget = s
                showingRemove = true
            } else {
                showMessage("Not found", "No item called \u{201C}\(command.name)\u{201D} to remove.")
            }

        case .increase, .decrease:
            if let s = findSupply(named: command.name) {
                let delta = command.operation == .increase ? command.quantity : -command.quantity
                adjustTarget = s
                adjustText = String(max(0, s.quantity + delta))
                showingAdjust = true
            } else {
                // Not in the list yet → treat as a new item to review.
                presentAdd(name: command.name, quantity: command.quantity, unit: command.unit ?? "box")
            }

        case .unknown:
            showMessage("Didn't catch that",
                        "I heard \u{201C}\(transcript)\u{201D}. Try \u{201C}add one dish soap\u{201D} or \u{201C}shampoo minus one\u{201D}.")
        }
    }

    private func presentAdd(name: String, quantity: Int, unit: String) {
        prefillName = name
        prefillQuantity = max(0, quantity)
        prefillUnit = unit
        showingAdd = true
    }

    /// Case- and plural-insensitive lookup against the current list.
    private func findSupply(named name: String) -> Supply? {
        let target = normalizeForMatch(name)
        guard !target.isEmpty else { return nil }
        if let exact = supplies.first(where: { normalizeForMatch($0.name) == target }) {
            return exact
        }
        return supplies.first {
            let n = normalizeForMatch($0.name)
            return n.contains(target) || target.contains(n)
        }
    }

    private func normalizeForMatch(_ s: String) -> String {
        RuleBasedParser.singular(s.lowercased().trimmingCharacters(in: .whitespaces))
    }

    private func showMessage(_ title: String, _ body: String) {
        messageTitle = title
        messageBody = body
        showingMessage = true
    }

    /// On first launch (no saved units yet), seed a few common ones.
    private func seedDefaultUnitsIfNeeded() {
        guard units.isEmpty else { return }
        for name in ["box", "bottle", "bag", "roll", "pack", "can"] {
            context.insert(UnitOption(name: name))
        }
    }
}

/// A single row: name, current count, and quick +/- steppers.
struct SupplyRow: View {
    @Bindable var supply: Supply

    var body: some View {
        HStack {
            VStack(alignment: .leading) {
                Text(supply.name)
                    .font(.headline)
                Text("\(supply.quantity) \(supply.unit)\(supply.quantity == 1 ? "" : "s")")
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
            }
            Spacer()
            Button {
                if supply.quantity > 0 { supply.quantity -= 1 }
            } label: {
                Image(systemName: "minus.circle")
            }
            .buttonStyle(.borderless)

            Text("\(supply.quantity)")
                .font(.title3.monospacedDigit())
                .frame(minWidth: 32)

            Button {
                supply.quantity += 1
            } label: {
                Image(systemName: "plus.circle")
            }
            .buttonStyle(.borderless)
        }
    }
}

/// Sheet for adding a new supply, with a typeable unit field + dropdown.
/// Can be pre-filled from a voice command.
struct AddSupplyView: View {
    @Environment(\.modelContext) private var context
    @Environment(\.dismiss) private var dismiss
    @Query(sort: \UnitOption.name) private var units: [UnitOption]

    @State private var name: String
    @State private var unit: String
    @State private var quantity: Int
    @State private var rememberUnit = true

    init(initialName: String = "", initialQuantity: Int = 1, initialUnit: String = "box") {
        _name = State(initialValue: initialName)
        _quantity = State(initialValue: max(0, initialQuantity))
        _unit = State(initialValue: initialUnit)
    }

    var body: some View {
        NavigationStack {
            Form {
                TextField("Name (e.g. dish soap)", text: $name)

                HStack {
                    TextField("Unit (e.g. box, bottle, bag)", text: $unit)
                        .autocorrectionDisabled()
                        .textInputAutocapitalization(.never)
                    Menu {
                        ForEach(units) { option in
                            Button(option.name) { unit = option.name }
                        }
                    } label: {
                        Image(systemName: "chevron.down.circle")
                    }
                }

                if isNewUnit {
                    Toggle("Save \u{201C}\(trimmedUnit)\u{201D} as a unit", isOn: $rememberUnit)
                }

                Stepper("Quantity: \(quantity)", value: $quantity, in: 0...999)
            }
            .navigationTitle("Add Supply")
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel") { dismiss() }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Add") { add() }
                        .disabled(name.trimmingCharacters(in: .whitespaces).isEmpty)
                }
            }
        }
    }

    private var trimmedUnit: String {
        unit.trimmingCharacters(in: .whitespaces)
    }

    private var isNewUnit: Bool {
        guard !trimmedUnit.isEmpty else { return false }
        return !units.contains { $0.name.caseInsensitiveCompare(trimmedUnit) == .orderedSame }
    }

    private func add() {
        let trimmedName = name.trimmingCharacters(in: .whitespaces)
        guard !trimmedName.isEmpty else { return }

        if isNewUnit && rememberUnit {
            context.insert(UnitOption(name: trimmedUnit))
        }
        context.insert(Supply(name: trimmedName, quantity: quantity, unit: trimmedUnit))
        dismiss()
    }
}

#Preview {
    ContentView()
        .modelContainer(for: [Supply.self, UnitOption.self], inMemory: true)
}
