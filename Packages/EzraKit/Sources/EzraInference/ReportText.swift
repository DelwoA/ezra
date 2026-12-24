import Foundation

// What the test reports share. They are English on every phone, because the person who runs a test sends the result
// to the people who build the app.

/// The domain and the code are what Apple documents. The description can hold more than we want to show.
func nameAndNumber(of error: any Error) -> String {
    let error = error as NSError
    return "\(error.domain) \(error.code)"
}

extension ProcessInfo.ThermalState {
    var name: String {
        switch self {
        case .nominal: "nominal"
        case .fair: "fair"
        case .serious: "serious"
        case .critical: "critical"
        @unknown default: "unknown"
        }
    }
}

extension Duration {
    var inTenths: String { String(format: "%.1f s", self / .seconds(1)) }
    var inHundredths: String { String(format: "%.2f s", self / .seconds(1)) }
}
