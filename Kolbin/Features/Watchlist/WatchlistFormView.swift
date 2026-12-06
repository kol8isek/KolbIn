import SwiftUI

// Formulář Nový seznam / Přejmenovat seznam. Ve Figmě není, je složený ze stejných
// prvků jako formulář účtu: Zrušit a Uložit nahoře, pole Název, hlavní tlačítko dole.
struct WatchlistFormView: View {
    // nil = nový seznam, jinak přejmenovávaný seznam.
    let watchlist: Watchlist?
    // Zavolá se s novým seznamem po jeho založení: obrazovka Sledované ho vybere,
    // Detail aktiva do něj přidá otevřené aktivum.
    var onCreated: (Watchlist) -> Void = { _ in }

    @Environment(WatchlistService.self) private var service
    @Environment(\.dismiss) private var dismiss

    @State private var name: String
    @State private var errorMessage: String?
    @State private var isSaving = false
    @State private var isConfirmingDiscard = false

    // _name = State(initialValue:) nastaví hodnotu @State ještě před prvním zobrazením.
    init(watchlist: Watchlist?, onCreated: @escaping (Watchlist) -> Void = { _ in }) {
        self.watchlist = watchlist
        self.onCreated = onCreated
        _name = State(initialValue: watchlist?.name ?? "")
    }

    var body: some View {
        NavigationStack {
            ScrollView {
                FormField(label: "Název", text: $name, prompt: "Např. Technologie")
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
                            Text(watchlist == nil ? "Vytvořit seznam" : "Uložit změny")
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
            .navigationTitle(watchlist == nil ? "Nový seznam" : "Přejmenovat seznam")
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
            .discardChangesDialog(isPresented: $isConfirmingDiscard) {
                dismiss()
            }
        }
        // Rozepsaný formulář (a formulář během ukládání) nejde zavřít stažením dolů,
        // jen tlačítkem Zrušit, které se na zahození změn zeptá.
        .interactiveDismissDisabled(isSaving || hasChanges)
    }

    // Liší se název od toho, se kterým se formulář otevřel?
    private var hasChanges: Bool {
        name != (watchlist?.name ?? "")
    }

    private var trimmedName: String {
        name.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    private var canSave: Bool {
        !trimmedName.isEmpty && !isSaving
    }

    private func save() {
        let input = WatchlistInput(name: trimmedName)
        if let error = WatchlistService.validationError(for: input, existing: service.watchlists,
                                                        editingId: watchlist?.id) {
            errorMessage = error
            return
        }

        errorMessage = nil
        isSaving = true
        Task {
            do {
                if let watchlist {
                    try await service.rename(watchlist, with: input)
                } else {
                    let created = try await service.create(input)
                    onCreated(created)
                }
                dismiss()
            } catch {
                errorMessage = error.localizedDescription
                isSaving = false
            }
        }
    }
}

#Preview("Nový seznam") {
    WatchlistFormView(watchlist: nil)
        .environment(WatchlistService(watchlists: SampleData.watchlists, items: SampleData.watchlistItems,
                                      assets: SampleData.assets))
}

#Preview("Přejmenování · tmavý") {
    WatchlistFormView(watchlist: SampleData.watchlists[0])
        .environment(WatchlistService(watchlists: SampleData.watchlists, items: SampleData.watchlistItems,
                                      assets: SampleData.assets))
        .preferredColorScheme(.dark)
}
