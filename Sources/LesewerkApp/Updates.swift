import LesewerkCore
import Sparkle
import SwiftUI

/// Updates through Sparkle: reads the appcast of the latest release (SUFeedURL
/// in Info.plist), asks, then downloads, verifies (EdDSA, SUPublicEDKey) and
/// installs. The app itself stays without network access: Sparkle's
/// downloader and installer run as its own XPC services.
@MainActor
enum Updates {
    /// Only release builds update: a local build (`0.2.0+5.gabc1234`) has
    /// build number 1, which Sparkle would take for older than every release.
    static let controller: SPUStandardUpdaterController? = {
        let version = Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String ?? ""
        guard !version.isEmpty, !version.contains("+") else { return nil }
        return SPUStandardUpdaterController(startingUpdater: true, updaterDelegate: nil, userDriverDelegate: nil)
    }()
}

struct UpdateCommands: Commands {
    var body: some Commands {
        CommandGroup(after: .appInfo) {
            Button(L("Check for Updates…")) { Updates.controller?.checkForUpdates(nil) }
                .disabled(Updates.controller == nil)
        }
    }
}
