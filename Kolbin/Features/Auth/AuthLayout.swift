import SwiftUI
import UIKit

// Společné rozložení obrazovek účtu (Přihlášení, Registrace, Ověření e-mailu…):
// obsah se dá posouvat a tlačítka jsou přilepená dole; při psaní se posunou nad klávesnici.
// Dole je hlavní tlačítko a pod ním vedlejší odkaz. Když je vidět klávesnice, vedlejší
// odkaz se schová, aby se pole vešla nad klávesnici (stejnou cestu nabízí tlačítko Zpět).
//
//     AuthScreenLayout {
//         … nadpis a pole …
//     } actions: {
//         Button("Přihlásit se") { … }
//     } secondaryActions: {
//         Button("Vytvořit účet") { … }
//     }
struct AuthScreenLayout<Content: View, Actions: View, SecondaryActions: View>: View {
    @ViewBuilder var content: Content
    @ViewBuilder var actions: Actions
    @ViewBuilder var secondaryActions: SecondaryActions

    @State private var isKeyboardVisible = false

    var body: some View {
        ScrollView {
            content
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(.horizontal, 24)
                .padding(.top, 8)
                .padding(.bottom, 16)
        }
        // Tažením obsahu dolů se klávesnice schová.
        .scrollDismissesKeyboard(.interactively)
        .safeAreaInset(edge: .bottom) {
            VStack(spacing: 12) {
                actions
                if !isKeyboardVisible {
                    secondaryActions
                }
            }
            .padding(.horizontal, 24)
            .padding(.vertical, 8)
            .background(Color(.bgCanvas))
        }
        .background(Color(.bgCanvas))
        .navigationBarTitleDisplayMode(.inline)
        // iOS posílá oznámení, když se klávesnice začne ukazovat a schovávat.
        // onReceive je zachytí a podle nich se vedlejší odkaz schová, nebo ukáže.
        .onReceive(NotificationCenter.default.publisher(for: UIResponder.keyboardWillShowNotification)) { _ in
            withAnimation(.easeInOut(duration: 0.2)) { isKeyboardVisible = true }
        }
        .onReceive(NotificationCenter.default.publisher(for: UIResponder.keyboardWillHideNotification)) { _ in
            withAnimation(.easeInOut(duration: 0.2)) { isKeyboardVisible = false }
        }
    }
}

// Záhlaví se velkou ikonou, nadpisem a textem uprostřed (Ověření e-mailu, Zapomenuté heslo…).
// Text je typu Text, aby šlo část zvýraznit (např. e-mailovou adresu tučně).
struct AuthIconHeader: View {
    let systemImage: String
    let title: String
    let message: Text

    var body: some View {
        VStack(spacing: 20) {
            IconBadge(systemImage: systemImage)

            VStack(spacing: 10) {
                Text(title)
                    .textStyle(.heading1)
                    .foregroundStyle(Color(.textPrimary))
                    .accessibilityAddTraits(.isHeader)
                message
                    .textStyle(.textRegular)
                    .foregroundStyle(Color(.textSecondary))
            }
            .multilineTextAlignment(.center)
        }
        .frame(maxWidth: .infinity)
        .padding(.top, 16)
    }
}

// Dočasná obrazovka pro funkce, které přibudou později (podmínky a zásady před vydáním).
struct AuthComingSoonView: View {
    let title: String
    let systemImage: String
    let step: String

    var body: some View {
        ComingSoonView(title: title, systemImage: systemImage, step: step)
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .background(Color(.bgCanvas))
            .navigationTitle(title)
            .navigationBarTitleDisplayMode(.inline)
    }
}
