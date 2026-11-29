import SwiftUI

// Chybová hláška ve formuláři: červený text s ikonou přímo na obrazovce
// (Apple doporučuje ukazovat chyby v rozhraní, ne v samostatném okně).
struct FormErrorText: View {
    let message: String

    init(_ message: String) {
        self.message = message
    }

    var body: some View {
        Label(message, systemImage: "exclamationmark.circle.fill")
            .textStyle(.descriptionRegular)
            .foregroundStyle(Color(.statusNegative))
            .frame(maxWidth: .infinity, alignment: .leading)
    }
}
