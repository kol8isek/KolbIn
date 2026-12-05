import SwiftUI

// Číselná klávesnice a tečky pro zadávání PINu (Vytvoření PINu, Odemknutí)
// a rozložení celé obrazovky se zadáním PINu (PINEntryLayout, na konci souboru).
//
//     PINDots(filledCount: pin.count, shakes: wrongAttempts)
//     NumberPad(onDigit: { pin.append(String($0)) }, onDelete: { pin.removeLast() })

// Vzhled: na běžném pozadí, nebo na modré ploše značky (obrazovka Odemknutí).
enum PINPadStyle {
    case standard
    case onBrand
}

// Řada šesti teček: vyplněná tečka = zadaná číslice. Číslice samotné vidět nejsou.
struct PINDots: View {
    let filledCount: Int
    var length = PINRecord.length
    var style: PINPadStyle = .standard
    // Každé zvýšení čísla tečkami zatřese a telefon krátce zavibruje (špatný PIN).
    var shakes = 0

    var body: some View {
        HStack(spacing: 18) {
            ForEach(0..<length, id: \.self) { index in
                let isFilled = index < filledCount
                Circle()
                    .fill(isFilled ? filledColor : .clear)
                    .overlay {
                        Circle().strokeBorder(isFilled ? .clear : emptyColor, lineWidth: 1.5)
                    }
                    .frame(width: 14, height: 14)
            }
        }
        .modifier(ShakeEffect(shakes: CGFloat(shakes)))
        .animation(.linear(duration: 0.4), value: shakes)
        // sensoryFeedback (iOS 17): při změně hodnoty telefon zavibruje jako při chybě.
        .sensoryFeedback(.error, trigger: shakes)
        // VoiceOver přečte celou řadu najednou, ne každou tečku zvlášť.
        .accessibilityElement()
        .accessibilityLabel("Zadáno \(filledCount) z \(length) číslic")
    }

    private var filledColor: Color {
        style == .onBrand ? .white : Color(.textBrand)
    }

    private var emptyColor: Color {
        style == .onBrand ? .white.opacity(0.5) : Color(.borderStrong)
    }
}

// Zatřesení do stran. GeometryEffect posouvá obsah podle čísla, které SwiftUI při animaci
// plynule mění (animatableData). Z 0 na 1 proběhnou tři kmity sinusovky.
private struct ShakeEffect: GeometryEffect {
    var shakes: CGFloat

    var animatableData: CGFloat {
        get { shakes }
        set { shakes = newValue }
    }

    func effectValue(size: CGSize) -> ProjectionTransform {
        ProjectionTransform(CGAffineTransform(translationX: 8 * sin(shakes * .pi * 6), y: 0))
    }
}

// Klávesnice 3 × 4: číslice 1–9, dole volitelné tlačítko Face ID, nula a mazání.
struct NumberPad: View {
    var style: PINPadStyle = .standard
    // Ikona tlačítka vlevo dole (Face ID). nil = místo zůstane prázdné.
    var biometryIcon: String? = nil
    var biometryLabel = "Face ID"
    var onBiometry: () -> Void = {}
    let onDigit: (Int) -> Void
    let onDelete: () -> Void

    // Velikost a mezery kláves podle Figmy.
    private let keySize: CGFloat = 78
    private let rows = [[1, 2, 3], [4, 5, 6], [7, 8, 9]]

    var body: some View {
        VStack(spacing: 14) {
            ForEach(rows, id: \.self) { row in
                HStack(spacing: 26) {
                    ForEach(row, id: \.self) { digit in
                        digitKey(digit)
                    }
                }
            }
            HStack(spacing: 26) {
                if let biometryIcon {
                    iconKey(biometryIcon, label: biometryLabel, action: onBiometry)
                } else {
                    Color.clear.frame(width: keySize, height: keySize)
                }
                digitKey(0)
                iconKey("delete.left", label: "Smazat", action: onDelete)
            }
        }
    }

    private func digitKey(_ digit: Int) -> some View {
        Button {
            onDigit(digit)
        } label: {
            Text("\(digit)")
                .textStyle(.keypad)
                .lineLimit(1)
                .minimumScaleFactor(0.5)
                .foregroundStyle(style == .onBrand ? .white : Color(.textPrimary))
                .frame(width: keySize, height: keySize)
                .background { keyBackground }
                .contentShape(Circle())
        }
        .buttonStyle(PressableButtonStyle())
    }

    // Klávesa bez kruhu (Face ID, mazání), jen ikona.
    private func iconKey(_ systemImage: String, label: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Image(systemName: systemImage)
                .iconFont(size: 26, weight: .regular)
                .foregroundStyle(style == .onBrand ? .white : Color(.textPrimary))
                .frame(width: keySize, height: keySize)
                .contentShape(Circle())
        }
        .buttonStyle(PressableButtonStyle())
        .accessibilityLabel(label)
    }

    @ViewBuilder private var keyBackground: some View {
        switch style {
        case .standard:
            Circle()
                .fill(Color(.bgSurface))
                .cardShadow()
        case .onBrand:
            Circle()
                .fill(.white.opacity(0.12))
                .overlay { Circle().strokeBorder(.white.opacity(0.18), lineWidth: 1) }
        }
    }
}

// Rozložení obrazovky se zadáním PINu: nadpis, popis, tečky, místo pro chybu a klávesnice
// dole. Používá ho Vytvoření PINu i ověření PINem před smazáním účtu.
struct PINEntryLayout: View {
    let title: String
    let subtitle: String
    let filledCount: Int
    let errorMessage: String?
    let shakes: Int
    let onDigit: (Int) -> Void
    let onDelete: () -> Void

    var body: some View {
        // Obsah je v ScrollView, aby se dal posunout, když se na malý iPhone s velkým písmem
        // nevejde. minHeight = výška obrazovky: když se vejde, klávesnice zůstane dole.
        // maxWidth: .infinity roztáhne obsah na celou šířku, takže je na středu
        // (bez něj by byl úzký jako klávesnice a přilepený k levému okraji).
        // GeometryReader zjistí, kolik místa je k dispozici.
        GeometryReader { proxy in
            ScrollView {
                content
                    .padding(.horizontal, 24)
                    .frame(maxWidth: .infinity, minHeight: proxy.size.height)
            }
            // Posouvat jde, jen když se obsah nevejde (jinak se obrazovka ani nehne).
            .scrollBounceBehavior(.basedOnSize)
        }
        .background(Color(.bgCanvas))
    }

    private var content: some View {
        VStack(spacing: 0) {
            VStack(spacing: 10) {
                Text(title)
                    .textStyle(.heading1)
                    .foregroundStyle(Color(.textPrimary))
                    .accessibilityAddTraits(.isHeader)
                Text(subtitle)
                    .textStyle(.textRegular)
                    .foregroundStyle(Color(.textSecondary))
                    .multilineTextAlignment(.center)
            }
            .padding(.top, 16)

            PINDots(filledCount: filledCount, shakes: shakes)
                .padding(.top, 40)

            // Místo pro chybu je vyhrazené pořád, aby se klávesnice neposouvala.
            Group {
                if let errorMessage {
                    FormErrorText(errorMessage)
                        .fixedSize()
                } else {
                    Text(" ").textStyle(.descriptionRegular)
                }
            }
            .padding(.top, 16)

            Spacer(minLength: 16)

            NumberPad(onDigit: onDigit, onDelete: onDelete)
                .padding(.bottom, 16)
        }
    }
}
