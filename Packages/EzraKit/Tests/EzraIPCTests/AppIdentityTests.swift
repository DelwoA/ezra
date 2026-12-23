import EzraIPC
import Testing

@Suite struct AppIdentityTests {
    private let info: [String: Any] = [
        "CFBundleDisplayName": "Test Voice",
        "AppBundleIDBase": "com.example.voice",
        "AppGroupID": "group.com.example.voice",
        "AppURLScheme": "testvoice",
    ]

    @Test func readsEveryValue() throws {
        let identity = try AppIdentity(infoDictionary: info)
        #expect(identity.displayName == "Test Voice")
        #expect(identity.bundleIDBase == "com.example.voice")
        #expect(identity.appGroupID == "group.com.example.voice")
        #expect(identity.urlScheme == "testvoice")
    }

    @Test(arguments: ["CFBundleDisplayName", "AppBundleIDBase", "AppGroupID", "AppURLScheme"])
    func namesTheMissingKey(key: String) {
        var info = info
        info[key] = nil
        #expect(throws: AppIdentity.ReadError.missing(key: key)) { try AppIdentity(infoDictionary: info) }
        info[key] = ""
        #expect(throws: AppIdentity.ReadError.missing(key: key)) { try AppIdentity(infoDictionary: info) }
    }

    @Test func rejectsAPlaceholderTheBuildDidNotReplace() {
        var info = info
        info["AppGroupID"] = "group.$(APP_BUNDLE_ID_BASE)"
        #expect(
            throws: AppIdentity.ReadError.unresolved(key: "AppGroupID", value: "group.$(APP_BUNDLE_ID_BASE)")
        ) { try AppIdentity(infoDictionary: info) }
    }
}
