import Foundation
import IOKit.ps

/// Питание Mac: от сети или от батареи и сколько осталось.
@MainActor
final class Power: ObservableObject {
    @Published private(set) var onBattery = false
    @Published private(set) var percent = 100
    private var source: CFRunLoopSource?

    init() {
        refresh()
        let me = Unmanaged.passUnretained(self).toOpaque()
        source = IOPSNotificationCreateRunLoopSource({ context in
            guard let context else { return }
            let power = Unmanaged<Power>.fromOpaque(context).takeUnretainedValue()
            MainActor.assumeIsolated { power.refresh() }
        }, me)?.takeRetainedValue()
        if let source { CFRunLoopAddSource(CFRunLoopGetMain(), source, .commonModes) }
    }

    private func refresh() {
        guard let blob = IOPSCopyPowerSourcesInfo()?.takeRetainedValue(),
              let list = IOPSCopyPowerSourcesList(blob)?.takeRetainedValue() as? [CFTypeRef] else { return }
        for ps in list {
            guard let info = IOPSGetPowerSourceDescription(blob, ps)?.takeUnretainedValue() as? [String: Any],
                  info[kIOPSTypeKey] as? String == kIOPSInternalBatteryType else { continue }
            onBattery = info[kIOPSPowerSourceStateKey] as? String == kIOPSBatteryPowerValue
            let now = info[kIOPSCurrentCapacityKey] as? Int ?? 100
            let max = info[kIOPSMaxCapacityKey] as? Int ?? 100
            percent = max > 0 ? now * 100 / max : 100
        }
    }
}
