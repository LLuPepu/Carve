import SwiftUI

struct BootView: View {
    @ObservedObject var sensor: BootSensor
    @Environment(\.dismiss) private var dismiss
    @State private var flat: Vec3?
    @State private var note: String?

    var body: some View {
        NavigationStack {
            List {
                Section("Segnale") {
                    HStack {
                        Image(systemName: sensor.isReceiving ? "checkmark.circle.fill" : "xmark.circle")
                            .foregroundStyle(sensor.isReceiving ? .green : .orange).font(.title2)
                        VStack(alignment: .leading) {
                            Text(sensor.isReceiving ? "Ricevo i movimenti" : "Nessun dato dalla AirPod").font(.headline)
                            if !sensor.side.isEmpty, sensor.isReceiving { Text("AirPod \(sensor.side)").foregroundStyle(.secondary) }
                            if let m = sensor.message { Text(m).foregroundStyle(.secondary) }
                        }
                    }
                    if let e = sensor.edge {
                        LabeledContent("Inclinazione laterale") {
                            Text(Fmt.deg(e)).font(.system(size: 34, weight: .bold, design: .rounded)).monospacedDigit()
                        }
                    }
                }

                Section("Prima di fissarla") {
                    step(1, "Con le AirPods collegate, apri Impostazioni, tocca il loro nome e disattiva Rilevamento automatico dell'orecchio.")
                    step(2, "Usa una sola AirPod e lascia l'altra nella custodia: il sistema trasmette i movimenti di una alla volta.")
                    step(3, "Mettila sul lato esterno della gamba, 2-3 cm sotto il ginocchio, in una fascia elastica sotto i pantaloni. Non deve muoversi.")
                }

                Section {
                    Button {
                        if let p = sensor.steadyPose() { flat = p; note = "Fatto. Ora inclina la gamba di lato di circa 30°." }
                        else { note = "Tieni ferma la gamba per 2 secondi e riprova." }
                    } label: { Label("1. Gamba dritta e ferma", systemImage: flat == nil ? "circle" : "checkmark.circle.fill") }

                    Button {
                        guard let f = flat else { return }
                        guard let p = sensor.steadyPose() else { note = "Tieni ferma la gamba per 2 secondi e riprova."; return }
                        if let c = BootCalibration(flat: f, tilted: p) {
                            sensor.save(c); flat = nil; note = "Calibrazione salvata."
                        } else { note = "Inclinala di più: servono almeno 10°." }
                    } label: { Label("2. Gamba inclinata di lato e ferma", systemImage: "circle") }
                        .disabled(flat == nil)
                    if let note { Text(note).foregroundStyle(Theme.coral) }
                } header: { Text("Calibrazione") } footer: {
                    Text("Rifalla ogni volta che sposti la AirPod. Al passo 2 inclina solo di lato, non in avanti.")
                }
                .disabled(!sensor.isReceiving)
            }
            .navigationTitle("AirPod")
            .toolbar { Button("Fine") { dismiss() } }
        }
        .onAppear { sensor.start() }
        .onDisappear { sensor.stop() }
    }

    private func step(_ n: Int, _ t: String) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: 12) {
            Text("\(n)").font(.headline).foregroundStyle(Theme.coral)
            Text(t)
        }
    }
}
