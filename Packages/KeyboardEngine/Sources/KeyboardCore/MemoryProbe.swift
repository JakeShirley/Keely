import Foundation
#if canImport(Darwin)
import Darwin
#endif

/// Reads the process's physical footprint, the number jetsam uses to kill
/// keyboard extensions. Used by the debug HUD and the memory budget tests.
public enum MemoryProbe {
    /// Target budget for the keyboard extension (the real limit is ~60–70 MB).
    public static let budgetBytes: UInt64 = 40 * 1024 * 1024

    public static func physicalFootprint() -> UInt64? {
        #if canImport(Darwin)
        var info = task_vm_info_data_t()
        var count = mach_msg_type_number_t(MemoryLayout<task_vm_info_data_t>.size / MemoryLayout<natural_t>.size)
        let kr = withUnsafeMutablePointer(to: &info) {
            $0.withMemoryRebound(to: integer_t.self, capacity: Int(count)) {
                task_info(mach_task_self_, task_flavor_t(TASK_VM_INFO), $0, &count)
            }
        }
        return kr == KERN_SUCCESS ? info.phys_footprint : nil
        #else
        return nil
        #endif
    }

    /// Highest physical footprint since the process started (what jetsam
    /// compares against its limit).
    public static func peakPhysicalFootprint() -> UInt64? {
        #if canImport(Darwin)
        var info = task_vm_info_data_t()
        var count = mach_msg_type_number_t(MemoryLayout<task_vm_info_data_t>.size / MemoryLayout<natural_t>.size)
        let kr = withUnsafeMutablePointer(to: &info) {
            $0.withMemoryRebound(to: integer_t.self, capacity: Int(count)) {
                task_info(mach_task_self_, task_flavor_t(TASK_VM_INFO), $0, &count)
            }
        }
        return kr == KERN_SUCCESS ? UInt64(info.ledger_phys_footprint_peak) : nil
        #else
        return nil
        #endif
    }

    public static func formatted(_ bytes: UInt64?) -> String {
        guard let bytes else { return "n/a" }
        return String(format: "%.1f MB", Double(bytes) / 1_048_576)
    }
}
