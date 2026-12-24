import Foundation

/// How much memory this process uses, and how much iOS still allows it. For the test reports and the load guard.
public struct ProcessMemory: Equatable, Sendable {
    /// Bytes that count against the limit of the process. Nil if iOS does not say.
    public var used: UInt64?
    /// Bytes until iOS ends the process. 0 when iOS does not know, and where there is no limit: on a Mac, and in
    /// the Simulator.
    public var left: UInt64

    public init(used: UInt64?, left: UInt64) {
        self.used = used
        self.left = left
    }

    public static var current: ProcessMemory {
        #if os(iOS) && !targetEnvironment(simulator)
            let left = UInt64(os_proc_available_memory())
        #else
            let left: UInt64 = 0
        #endif
        return ProcessMemory(used: info?.phys_footprint, left: left)
    }

    /// The most that this process has used at any moment since it started. Nil if iOS does not say.
    public static var highest: UInt64? {
        info.map { UInt64(max($0.ledger_phys_footprint_peak, 0)) }
    }

    private static var info: task_vm_info_data_t? {
        var info = task_vm_info_data_t()
        let size = MemoryLayout<task_vm_info_data_t>.size / MemoryLayout<integer_t>.size
        var count = mach_msg_type_number_t(size)
        let status = withUnsafeMutablePointer(to: &info) {
            $0.withMemoryRebound(to: integer_t.self, capacity: size) {
                task_info(mach_task_self_, task_flavor_t(TASK_VM_INFO), $0, &count)
            }
        }
        return status == KERN_SUCCESS ? info : nil
    }

    /// Such as "20.0 MB used, 40.0 MB left".
    public var text: String {
        "\(used.map(Self.megabytes) ?? "unknown") used, \(left == 0 ? "unknown" : Self.megabytes(left)) left"
    }

    public static func megabytes(_ bytes: UInt64) -> String {
        String(format: "%.1f MB", Double(bytes) / 1_048_576)
    }
}

public enum Hardware {
    /// Such as "iPhone13,2" for the iPhone 12.
    public static var identifier: String {
        // The Simulator reports the Mac's processor, and puts the iPhone's identifier here.
        if let simulated = ProcessInfo.processInfo.environment["SIMULATOR_MODEL_IDENTIFIER"] {
            return simulated
        }
        var info = utsname()
        uname(&info)
        return withUnsafeBytes(of: info.machine) {
            String(decoding: $0.prefix { $0 != 0 }, as: UTF8.self)
        }
    }
}
