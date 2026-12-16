import SwiftUI
import Speech
import ReplayKit

@main
struct SousTitresApp: App {
    var body: some Scene {
        WindowGroup { ContentView() }
    }
}

struct ContentView: View {
    @StateObject private var pip = CaptionPiP()
    @State private var speech = SFSpeechRecognizer.authorizationStatus()
    @AppStorage("fontSize") private var fontSize: Double = 60
    @State private var deeplKey = Shared.readConfig().deeplKey
    @State private var saved = false

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 18) {
                    LayerView(hosted: pip.displayLayer)
                        .aspectRatio(1280.0 / 400.0, contentMode: .fit)
                        .clipShape(RoundedRectangle(cornerRadius: 14))

                    if !Shared.groupWorks {
                        Text("⚠️ Le partage entre l'appli et la capture ne marche pas (App Group). Réinstalle avec Sideloadly.")
                            .foregroundStyle(.orange).font(.footnote)
                    }

                    // Étape 1
                    if speech == .authorized {
                        Label("Reconnaissance vocale autorisée", systemImage: "checkmark.circle.fill")
                            .foregroundStyle(.green)
                    } else {
                        Button {
                            SFSpeechRecognizer.requestAuthorization { s in
                                DispatchQueue.main.async { speech = s }
                            }
                        } label: { step("1", "Autoriser la reconnaissance vocale") }
                    }

                    // Étape 2
                    Button { pip.isActive ? pip.stop() : pip.start() } label: {
                        step("2", pip.isActive ? "Fenêtre flottante active (toucher pour fermer)"
                                               : "Ouvrir la fenêtre des sous-titres")
                    }

                    // Étape 3
                    HStack(spacing: 14) {
                        BroadcastButton()
                            .frame(width: 54, height: 54)
                            .background(Circle().fill(Color.accentColor))
                        Text("3. Appuie ici, puis « Commencer la diffusion »")
                            .font(.headline)
                    }

                    Text("4. Ouvre ta vidéo (YouTube, TikTok, Insta…) : les sous-titres en français s'affichent dans la fenêtre flottante. Tu peux la déplacer et l'agrandir.")
                        .font(.subheadline).foregroundStyle(.secondary)

                    if !pip.en.isEmpty {
                        Text("Anglais entendu : \(pip.en)")
                            .font(.footnote).foregroundStyle(.secondary)
                    }

                    VStack(alignment: .leading) {
                        Text("Taille du texte")
                        Slider(value: $fontSize, in: 36...90, step: 2)
                    }

                    DisclosureGroup("Traduction DeepL (optionnel, encore plus précis)") {
                        VStack(alignment: .leading, spacing: 8) {
                            Text("Sans clé, l'appli utilise Google Traduction (gratuit). Avec une clé DeepL gratuite (deepl.com/pro-api), la traduction est plus naturelle.")
                                .font(.footnote).foregroundStyle(.secondary)
                            TextField("Clé DeepL", text: $deeplKey)
                                .textFieldStyle(.roundedBorder)
                                .autocorrectionDisabled()
                                .textInputAutocapitalization(.never)
                            Button(saved ? "Enregistré ✓" : "Enregistrer") {
                                Shared.writeConfig(Config(deeplKey: deeplKey))
                                saved = true
                            }
                        }.padding(.top, 6)
                    }
                }
                .padding()
            }
            .navigationTitle("Sous-titres FR")
        }
        .preferredColorScheme(.dark)
        .onAppear { pip.fontSize = CGFloat(fontSize) }
        .onChange(of: fontSize) { _, v in pip.fontSize = CGFloat(v) }
    }

    private func step(_ n: String, _ text: String) -> some View {
        HStack {
            Text(n).bold().frame(width: 28, height: 28).background(Circle().fill(.white.opacity(0.15)))
            Text(text).font(.headline)
            Spacer()
        }
        .padding()
        .background(RoundedRectangle(cornerRadius: 12).fill(Color.accentColor.opacity(0.25)))
    }
}

// Affiche le calque vidéo des sous-titres (nécessaire pour la fenêtre flottante)
struct LayerView: UIViewRepresentable {
    let hosted: CALayer
    func makeUIView(context: Context) -> LayerHostView {
        let v = LayerHostView()
        v.backgroundColor = .black
        v.hosted = hosted
        return v
    }
    func updateUIView(_ uiView: LayerHostView, context: Context) {}
}

final class LayerHostView: UIView {
    var hosted: CALayer? {
        didSet {
            oldValue?.removeFromSuperlayer()
            if let h = hosted { layer.addSublayer(h) }
        }
    }
    override func layoutSubviews() {
        super.layoutSubviews()
        hosted?.frame = bounds
    }
}

// Bouton système pour lancer la capture du son des vidéos
struct BroadcastButton: UIViewRepresentable {
    func makeUIView(context: Context) -> RPSystemBroadcastPickerView {
        let v = RPSystemBroadcastPickerView(frame: CGRect(x: 0, y: 0, width: 54, height: 54))
        v.preferredExtension = (Bundle.main.bundleIdentifier ?? "com.ilyes.SousTitres") + ".Broadcast"
        v.showsMicrophoneButton = false
        return v
    }
    func updateUIView(_ uiView: RPSystemBroadcastPickerView, context: Context) {}
}
