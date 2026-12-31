import HousekeepingCore
import SwiftUI

/// What the Bin button does and says: empties a measured Bin after its confirm sheet, or opens Full Disk Access when
/// macOS won't let the app measure it. Absent while there is nothing to empty.
@MainActor
struct SidebarBin {
    let bytes: Int64
    let locked: Bool

    init?(_ space: DiskSpaceModel) {
        guard let trash = space.trash else { return nil }
        switch trash.state {
        case .measured:
            guard trash.items > 0, trash.bytes > 0 else { return nil }
            bytes = trash.bytes
            locked = false
        case .needsFullDiskAccess:
#if APP_STORE
            return nil
#else
            bytes = 0
            locked = true
#endif
        case .unavailable:
            return nil
        }
    }

    /// Short, for the row and the floating label.
    var text: String {
        locked ? "\(TrashWording.name) needs access" : DiskSpaceFormat.bytes(bytes) + " in the \(TrashWording.name)"
    }

    var help: String {
        locked ? "Allow HouseKeeper in Full Disk Access to measure the \(TrashWording.name)"
            : "Empty the \(TrashWording.name) on every disk (asks first)"
    }

    var spokenLabel: String { locked ? text : "Empty the \(TrashWording.name)" }
    var hint: String { locked ? "Opens System Settings" : "Asks before Finder empties it" }

    func perform(_ model: AppModel) {
        if locked { model.openFullDiskAccessSettings() } else { model.showingEmptyTrash = true }
    }
}

/// The startup disk's used space as a thin ring. A comet circles it while anything in the app scans or cleans.
struct SidebarDiskRing: View {
    @Environment(AppModel.self) private var model
    @Environment(\.ambientMotionAllowed) private var ambientMotionAllowed
    /// M25: counts the times Finder left the Bin empty; each one pings the ring once.
    @State private var bursts = 0

    var body: some View {
        let space = model.diskSpace
        // The shared rule: an unknown reading draws an empty ring instead of a full one (a full ring would claim the
        // disk is full when nothing was measured).
        let fraction = DiskSpaceFormat.usedRingFraction(space.disk)
        let tint = space.isLow ? Palette.warning : Palette.mint
        ZStack {
            if bursts > 0 { // M25: one ping when Finder leaves the Bin empty; still afterwards
                BurstRing(color: Palette.mint).padding(-3).id(bursts)
            }
            if model.activity != nil {
                CometRing(color: Palette.accentCyan, lineWidth: 1.5, period: 1.6, turns: ambientMotionAllowed)
                    .padding(-4)
                    .transition(.opacity.combined(with: .scale(scale: 0.8)))
            }
            Circle().stroke(Palette.cream.opacity(0.12), lineWidth: 3)
            Circle()
                .trim(from: 0, to: fraction)
                .stroke(LinearGradient(colors: [tint, tint.opacity(0.65)], startPoint: .top, endPoint: .bottom),
                        style: StrokeStyle(lineWidth: 3, lineCap: .round))
                .rotationEffect(.degrees(-90))
                .motionAnimation(Motion.chart, value: fraction)
            Image(systemName: "internaldrive")
                .font(TypeScale.glyph)
                .foregroundStyle(Palette.secondary)
        }
        .frame(width: 26, height: 26)
        .motionAnimation(Motion.snappy, value: model.activity != nil)
        .onChange(of: space.emptying) { was, now in
            if was, !now, space.trash.map({ $0.isMeasured && $0.items == 0 }) ?? false { bursts += 1 }
        }
    }
}

/// "58.4 GB free" over "of 494.4 GB". A change of 50 MB or more shows briefly as "+1.2 GB".
struct SidebarDiskDetails: View {
    let space: DiskSpaceModel
    @Environment(\.reduceMotionEffective) private var reduceMotion

    var body: some View {
        VStack(alignment: .leading, spacing: Metrics.pair) {
            HStack(spacing: Metrics.tight) {
                if let disk = space.disk {
                    RollingDiskBytes(bytes: disk.available, suffix: " free")
                } else {
                    Text("Checking disk…")
                }
                if let blip = space.blip {
                    DiskChangeBadge(blip: blip, compact: true).transition(reduceMotion ? .opacity : .diskBlip)
                }
            }
            .font(TypeScale.label)
            .foregroundStyle(Palette.cream)
            if let total = space.totalText {
                Text(total).font(TypeScale.footnote).foregroundStyle(Palette.tertiary).monospacedDigit()
            }
        }
        .lineLimit(1)
        .motionAnimation(Motion.snappy, value: space.blip)
    }
}

/// The Bin row's label. While Finder empties it, a working line takes the figure's place.
struct SidebarBinDetails: View {
    let bin: SidebarBin
    let emptying: Bool

    var body: some View {
        Group {
            if emptying {
                Text("Emptying the \(TrashWording.name)…").workingText()
            } else if bin.locked {
                Text(bin.text)
            } else {
                RollingDiskBytes(bytes: bin.bytes, suffix: " in the \(TrashWording.name)")
            }
        }
        .font(TypeScale.label)
        .foregroundStyle(Palette.secondary)
        .monospacedDigit()
        .lineLimit(1)
    }
}
