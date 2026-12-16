import AppKit
import LesewerkCore
import LesewerkRender
import SwiftUI

extension FolderAccess {
    /// Asks for a folder, suggesting `folder`; true if the user chose one.
    func ask(suggesting folder: URL) async -> Bool {
        let panel = NSOpenPanel()
        panel.canChooseDirectories = true
        panel.canChooseFiles = false
        panel.allowsMultipleSelection = false
        panel.directoryURL = folder
        panel.message = L("lesewerk may read the images and Markdown files in this folder and its subfolders.")
        panel.prompt = L("Allow")
        guard await panel.begin() == .OK, let url = panel.url else { return false }
        return remember(url)
    }
}

/// "Remove Folder Access" in the app menu: images already shown stay
/// until their window reloads; no folder is read again.
struct ImageFolderCommands: Commands {
    var body: some Commands {
        CommandGroup(after: .appSettings) {
            Button(L("Remove Folder Access")) {
                FolderAccess.shared.removeAll()
                Task { await ImageLoader.shared.forget() }
            }
        }
    }
}
