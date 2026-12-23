import LatticeKit
import SwiftUI

struct VerificationPanel: View {
    let model: Verification
    let phase: Verification.Phase
    let canRequest: Bool

    @ViewBuilder var body: some View {
        switch phase {
        case .idle:
            if canRequest {
                Button("Verify With Another Device…") { Task { await model.request() } }
                    .disabled(!model.ready)
            }
        case .unavailable:
            Text("Device verification is unavailable. Reopen Lattice to try again.")
        case let .invited(device, name):
            VStack(alignment: .leading, spacing: 12) {
                Text("Verification request").font(.headline)
                Text(name ?? "Another session").lineLimit(1)
                LabeledContent("Device ID", value: device).textSelection(.enabled)
                Text("Only accept if you started this request on your other device.")
                HStack {
                    Button("Ignore") { Task { await model.cancel() } }
                    Button("Accept") { Task { await model.accept() } }
                }
            }.padding(.vertical, 8)
        case .waiting:
            pending("Accept the request on a verified device.")
        case .exchanging:
            pending("Preparing the comparison…")
        case let .comparing(values):
            VStack(alignment: .leading, spacing: 12) {
                Text(values.count == 7 ? "Compare the emoji" : "Compare the numbers")
                    .font(.headline)
                Text("Check both devices. Every item must match in the same order.")
                HStack(spacing: 4) {
                    ForEach(values.indices, id: \.self) { i in
                        Text(values[i]).font(.system(size: 32)).monospacedDigit()
                            .frame(maxWidth: .infinity).accessibilityLabel("\(i + 1). \(values[i])")
                    }
                }.padding(.vertical, 8)
                HStack {
                    Button("Cancel") { Task { await model.cancel() } }
                    Spacer()
                    Button("Don’t Match", role: .destructive) {
                        Task { await model.respond(to: values, match: false) }
                    }
                    Button("They Match") {
                        Task { await model.respond(to: values, match: true) }
                    }.buttonStyle(.borderedProminent)
                }
            }.padding(.vertical, 8)
        case .approving:
            pending("Waiting for confirmation on your other device…")
        case .finished:
            result("Comparison complete. Check the device status above.")
        case .cancelled:
            result("Verification cancelled.")
        case .failed:
            result("Verification failed. Check both devices and try again.")
        }
    }

    private func pending(_ text: String) -> some View {
        HStack {
            ProgressView().controlSize(.small)
            Text(text)
            Spacer()
            Button("Cancel") { Task { await model.cancel() } }
        }
    }

    private func result(_ text: String) -> some View {
        HStack {
            Text(text)
            Spacer()
            Button("Done") { Task { await model.cancel() } }
        }
    }
}
