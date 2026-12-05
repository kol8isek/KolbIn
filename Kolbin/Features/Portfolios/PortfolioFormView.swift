import SwiftUI

// Formulář Nový účet / Upravit účet. Ve Figmě není, je složený ze stejných prvků
// jako Nová transakce: Zrušit a Uložit nahoře, pole pod sebou, hlavní tlačítko dole.
struct PortfolioFormView: View {
    // nil = nový účet, jinak upravovaný účet.
    let portfolio: Portfolio?

    @Environment(PortfolioService.self) private var service
    @Environment(\.dismiss) private var dismiss

    @State private var brokerId: Int?
    @State private var name: String
    @State private var currency: String
    @State private var note: String
    @State private var errorMessage: String?
    @State private var isSaving = false
    @State private var isConfirmingDiscard = false

    // Počáteční hodnoty polí: u úpravy z účtu, u nového účtu prázdné a měna CZK.
    // _name = State(initialValue:) nastaví hodnotu @State ještě před prvním zobrazením.
    init(portfolio: Portfolio?) {
        self.portfolio = portfolio
        _brokerId = State(initialValue: portfolio?.brokerId)
        _name = State(initialValue: portfolio?.name ?? "")
        _currency = State(initialValue: portfolio?.baseCurrency ?? "CZK")
        _note = State(initialValue: portfolio?.note ?? "")
    }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 20) {
                    brokerField

                    FormField(label: "Název", text: $name, prompt: "Např. XTB")
                        // Názvy brokerů („XTB“, „T212“) by automatická oprava přepisovala.
                        .autocorrectionDisabled()

                    currencyField

                    FormField(label: "Popis (nepovinný)", text: $note, prompt: "Např. Akcie a ETF")
                }
                .padding(.horizontal, 24)
                .padding(.top, 8)
                .padding(.bottom, 16)
            }
            .safeAreaInset(edge: .bottom) {
                VStack(spacing: 8) {
                    // Chyba je hned nad tlačítkem, aby ji nezakryla klávesnice.
                    if let errorMessage {
                        FormErrorText(errorMessage)
                    }

                    Button {
                        save()
                    } label: {
                        if isSaving {
                            ProgressView()
                                .tint(Color(.buttonOnPrimary))
                        } else {
                            Text(portfolio == nil ? "Přidat účet" : "Uložit změny")
                        }
                    }
                    .buttonStyle(AppButtonStyle(.primary))
                    .disabled(!canSave)
                }
                .padding(.horizontal, 24)
                .padding(.vertical, 8)
                .background(Color(.bgCanvas))
            }
            .background(Color(.bgCanvas))
            .navigationTitle(portfolio == nil ? "Nový účet" : "Upravit účet")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Zrušit") {
                        if hasChanges {
                            isConfirmingDiscard = true
                        } else {
                            dismiss()
                        }
                    }
                    .disabled(isSaving)
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Uložit") {
                        save()
                    }
                    .disabled(!canSave)
                }
            }
            // Výběr jiného brokera doplní název, dokud ho uživatel sám nezměnil.
            .onChange(of: brokerId) { oldId, newId in
                let oldBrokerName = service.brokers.first { $0.id == oldId }?.name
                let newBrokerName = service.brokers.first { $0.id == newId }?.name
                if let newBrokerName, name.isEmpty || name == oldBrokerName {
                    name = newBrokerName
                }
            }
            .discardChangesDialog(isPresented: $isConfirmingDiscard) {
                dismiss()
            }
        }
        // Rozepsaný formulář (a formulář během ukládání) nejde zavřít stažením dolů,
        // jen tlačítkem Zrušit, které se na zahození změn zeptá.
        .interactiveDismissDisabled(isSaving || hasChanges)
    }

    // Liší se pole od hodnot, se kterými se formulář otevřel (viz init)?
    private var hasChanges: Bool {
        brokerId != portfolio?.brokerId
            || name != (portfolio?.name ?? "")
            || currency != (portfolio?.baseCurrency ?? "CZK")
            || note != (portfolio?.note ?? "")
    }

    // MARK: - Pole

    // Broker ze seznamu, nebo „Jiný broker“ (účet pak na brokera neodkazuje).
    private var brokerField: some View {
        PickerField(label: "Broker", selection: $brokerId) {
            ForEach(service.brokers) { broker in
                // Optional(broker.id): vybraná hodnota je Int?, značky musí mít stejný typ.
                Text(broker.name).tag(Optional(broker.id))
            }
            Text("Jiný broker").tag(Int?.none)
        } value: {
            Text(service.brokers.first { $0.id == brokerId }?.name ?? "Jiný broker")
        }
    }

    private var currencyField: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text("Měna účtu")
                .textStyle(.smallBold)
                .foregroundStyle(Color(.textSecondary))
            Picker("Měna účtu", selection: $currency) {
                ForEach(currencyOptions, id: \.self) { code in
                    Text(code).tag(code)
                }
            }
            .pickerStyle(.segmented)
        }
    }

    // Nabízené měny. Kdyby měl upravovaný účet jinou měnu (např. založenou dřív),
    // přidá se do nabídky, aby zůstala vybraná.
    private var currencyOptions: [String] {
        Portfolio.currencies.contains(currency) ? Portfolio.currencies : Portfolio.currencies + [currency]
    }

    // MARK: - Uložení

    private var trimmedName: String {
        name.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    private var canSave: Bool {
        !trimmedName.isEmpty && !isSaving
    }

    private func save() {
        let trimmedNote = note.trimmingCharacters(in: .whitespacesAndNewlines)
        let input = PortfolioInput(
            name: trimmedName,
            brokerId: brokerId,
            baseCurrency: currency,
            note: trimmedNote.isEmpty ? nil : trimmedNote
        )
        if let error = PortfolioService.validationError(for: input, existing: service.portfolios,
                                                        editingId: portfolio?.id) {
            errorMessage = error
            return
        }

        errorMessage = nil
        isSaving = true
        Task {
            do {
                if let portfolio {
                    try await service.update(portfolio, with: input)
                } else {
                    try await service.create(input)
                }
                dismiss()
            } catch {
                errorMessage = error.localizedDescription
                isSaving = false
            }
        }
    }
}

#Preview("Nový účet") {
    PortfolioFormView(portfolio: nil)
        .environment(PortfolioService(portfolios: SampleData.portfolios, brokers: SampleData.brokers))
}

#Preview("Úprava · tmavý") {
    PortfolioFormView(portfolio: SampleData.portfolios[0])
        .environment(PortfolioService(portfolios: SampleData.portfolios, brokers: SampleData.brokers))
        .preferredColorScheme(.dark)
}
