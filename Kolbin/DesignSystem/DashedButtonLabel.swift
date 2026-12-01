import SwiftUI

// Popisek tlačítka s čárkovaným okrajem, jako „+ Přidat účet nebo import“ ve Figmě.
// Je to jen vzhled, do tlačítka se vkládá jako label:
//
//     Button { … } label: {
//         DashedButtonLabel(title: "Přidat účet", systemImage: "plus")
//     }
//     .buttonStyle(PressableButtonStyle())
struct DashedButtonLabel: View {
    let title: String
    let systemImage: String

    var body: some View {
        Label(title, systemImage: systemImage)
            .textStyle(.textBold)
            .foregroundStyle(Color(.textBrand))
            .multilineTextAlignment(.center)
            // Odstup od okraje, aby se delší text nedotýkal čárkovaného rámečku.
            .padding(.horizontal, 16)
            .frame(maxWidth: .infinity, minHeight: 64)
            .background {
                RoundedRectangle(cornerRadius: 24)
                    .strokeBorder(Color(.borderStrong), style: StrokeStyle(lineWidth: 1.5, dash: [6, 5]))
            }
            .contentShape(RoundedRectangle(cornerRadius: 24))
    }
}
