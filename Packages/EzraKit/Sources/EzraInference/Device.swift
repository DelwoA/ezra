import Foundation

/// What matters about this phone when choosing a model.
public struct Device: Equatable, Sendable {
    /// Such as "iPhone13,2" for the iPhone 12.
    public let identifier: String
    /// What `ProcessInfo.physicalMemory` reports, which is less than the advertised size.
    public let physicalMemory: UInt64

    public init(identifier: String, physicalMemory: UInt64) {
        self.identifier = identifier
        self.physicalMemory = physicalMemory
    }

    public static var current: Device {
        var info = utsname()
        uname(&info)
        let machine = withUnsafeBytes(of: info.machine) {
            String(decoding: $0.prefix { $0 != 0 }, as: UTF8.self)
        }
        return Device(
            // The Simulator reports the Mac's processor, and puts the iPhone's identifier here.
            identifier: ProcessInfo.processInfo.environment["SIMULATOR_MODEL_IDENTIFIER"] ?? machine,
            physicalMemory: ProcessInfo.processInfo.physicalMemory)
    }

    /// The oldest phone Ezra is made for, which is also the one the recommendation is about.
    public static let iPhone12 = Device(identifier: "iPhone13,2", physicalMemory: 4 << 30)

    /// The advertised memory in GB, as one of the sizes that decide between models.
    public var memoryClass: Int {
        switch Double(physicalMemory) / 1_073_741_824 {
        case ..<3: 2
        case ..<5: 4
        case ..<7: 6
        default: 8
        }
    }

    /// The A14 arrived in the iPhone 12, "iPhone13,x". Older chips are slower and Ezra is not tested on them.
    private var hasA14OrNewer: Bool {
        guard identifier.hasPrefix("iPhone"),
            let generation = identifier.dropFirst("iPhone".count).split(separator: ",").first.flatMap({
                Int($0)
            })
        else { return false }
        return generation >= 13
    }

    public func supports(_ model: ModelCatalog.Model) -> Bool {
        memoryClass >= model.minimumMemory
    }

    /// A starting point until milestone M1 has measurements from iPhones.
    public var recommendedModelID: String {
        hasA14OrNewer && memoryClass >= 4 ? "small.en" : "base.en"
    }
}
