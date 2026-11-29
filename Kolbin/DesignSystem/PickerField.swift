import SwiftUI

// Pole s výběrem z nabídky. Vypadá jako FormField (popisek nad polem, zaoblení 16),
// místo psaní se po klepnutí ukáže systémová nabídka (Menu) a vybraná položka má fajfku.
// Použije se pro výběr brokera a v kroku 2.3 pro výběr účtu u transakce.
//
//     PickerField(label: "Broker", selection: $brokerId) {
//         Text("XTB").tag(Optional(1))
//         Text("Jiný broker").tag(Int?.none)
//     } value: {
//         Text("XTB")
//     }
//
// Selection je typ vybrané hodnoty (tady Int? – id brokera, nebo nil). options jsou
// položky nabídky, value je to, co je vidět v poli (může mít i ikonu nebo logo).
struct PickerField<Selection: Hashable, Options: View, Value: View>: View {
    let label: String
    @Binding var selection: Selection
    @ViewBuilder let options: Options
    @ViewBuilder let value: Value

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text(label)
                .textStyle(.smallBold)
                .foregroundStyle(Color(.textSecondary))

            Menu {
                Picker(label, selection: $selection) {
                    options
                }
            } label: {
                HStack(spacing: 12) {
                    value
                        .textStyle(.textRegular)
                        .foregroundStyle(Color(.textPrimary))
                    Spacer(minLength: 8)
                    Image(systemName: "chevron.down")
                        .iconFont(size: 14, weight: .semibold)
                        .foregroundStyle(Color(.textTertiary))
                        .accessibilityHidden(true)
                }
                .padding(.horizontal, 16)
                .frame(minHeight: 54)
                .background(Color(.bgSurface), in: RoundedRectangle(cornerRadius: 16))
                .overlay {
                    RoundedRectangle(cornerRadius: 16)
                        .strokeBorder(Color(.borderSubtle), lineWidth: 1)
                }
                // Celé pole reaguje na klepnutí, ne jen text.
                .contentShape(RoundedRectangle(cornerRadius: 16))
            }
        }
    }
}
