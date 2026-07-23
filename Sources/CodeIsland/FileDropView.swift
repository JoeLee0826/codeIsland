import SwiftUI
import UniformTypeIdentifiers
import AppKit

/// A view that accepts file drops and forwards them via notification
struct FileDropView: View {
    var body: some View {
        Color.clear
            .onDrop(of: [.fileURL], isTargeted: nil) { providers, location in
                handleDrop(providers: providers)
                return true
            }
    }

    private func handleDrop(providers: [NSItemProvider]) {
        print("[FileDropView] handleDrop called with \(providers.count) providers")

        guard let provider = providers.first else {
            print("[FileDropView] No providers found")
            return
        }

        print("[FileDropView] Loading item from provider...")

        provider.loadItem(forTypeIdentifier: UTType.fileURL.identifier, options: nil) { item, error in
            if let error = error {
                print("[FileDropView] Error loading item: \(error)")
                return
            }

            guard let data = item as? Data,
                  let url = URL(dataRepresentation: data, relativeTo: nil) else {
                print("[FileDropView] Failed to get file URL from item: \(String(describing: item))")
                return
            }

            print("[FileDropView] File dropped: \(url.lastPathComponent)")
            print("[FileDropView] File path: \(url.path)")

            // Post notification on main thread
            DispatchQueue.main.async {
                print("[FileDropView] Posting notification...")
                NotificationCenter.default.post(
                    name: .fileDroppedOnPet,
                    object: url
                )
                print("[FileDropView] Notification posted")
            }
        }
    }
}
