import HousekeepingCore
import SwiftUI

/// Mapping a folder: the shared scanning page. How much is left can't be known before the walk ends, so it shows
/// what has been measured and never a fraction.
struct SpaceScanningView: View {
    let model: SpaceLensModel
    @State private var confirmStop = false
    @State private var stopping = false

    var body: some View {
        ScanPage(stage: ScanStage(style: .of(.spaceLens), title: "Mapping \(model.target.name)", roots: model.roots,
                                  startedAt: model.scanStarted, stopping: stopping,
                                  headline: .bytes("measured so far") { model.bytesMeasured },
                                  items: { model.itemsVisited }, path: { model.currentPath }),
                 promise: "Read-only scan. Nothing is moved or deleted.",
                 stop: { confirmStop = true }) {
            EmptyView()
        }
        .confirmationDialog("Stop mapping?", isPresented: $confirmStop) {
            Button("Stop and Show Results") {
                stopping = true
                model.stopScan()
            }
            Button("Keep Scanning", role: .cancel) {}
        } message: {
            Text("You'll see everything found so far. Folders that weren't reached are marked, and can't be selected.")
        }
    }
}
