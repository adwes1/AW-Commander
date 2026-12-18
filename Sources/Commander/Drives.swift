import AppKit
import Combine
import Core

@MainActor final class Drives: ObservableObject {
    @Published private(set) var items: [Drive] = []
    private var subscriptions = Set<AnyCancellable>()
    private var revision = 0

    init() {
        let center = NSWorkspace.shared.notificationCenter
        Publishers.MergeMany([NSWorkspace.didMountNotification, NSWorkspace.didUnmountNotification,
                              NSWorkspace.didRenameVolumeNotification, NSWorkspace.didWakeNotification]
            .map { center.publisher(for: $0) })
            .receive(on: DispatchQueue.main)
            .sink { [weak self] _ in self?.refresh() }
            .store(in: &subscriptions)
        refresh()
    }

    func refresh() {
        revision += 1
        let ticket = revision
        Task {
            let result = await Task.detached(priority: .utility) { Drive.mounted() }.value
            guard revision == ticket, let result, result != items else { return }
            items = result
        }
    }
}
