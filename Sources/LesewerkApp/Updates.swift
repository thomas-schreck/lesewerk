import LesewerkCore
import Sparkle
import SwiftUI

/// Updates through Sparkle: reads the appcast of the latest release (SUFeedURL
/// in Info.plist), asks, then downloads, verifies (EdDSA, SUPublicEDKey) and
/// installs. The app itself stays without network access: Sparkle's
/// downloader and installer run as its own XPC services.
@MainActor
enum Updates {
    /// Only release builds update: `make dist UPDATES=1` in the release
    /// workflow sets LesewerkUpdates. Any other build (build number 1) would
    /// otherwise be replaced by the first release; the version alone does not
    /// tell, since it comes from Info.plist when there is no git tag.
    static let controller: SPUStandardUpdaterController? = {
        guard Bundle.main.infoDictionary?["LesewerkUpdates"] as? Bool == true else { return nil }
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
