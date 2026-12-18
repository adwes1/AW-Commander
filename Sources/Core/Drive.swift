import Foundation

public struct Drive: Identifiable, Equatable, Sendable {
    public let url: URL
    public let name: String
    public let network: Bool
    public var id: String { url.path }

    public init(url: URL, name: String, network: Bool) {
        self.url = url
        self.name = name
        self.network = network
    }

    public static func mounted() -> [Drive]? {
        let keys: Set<URLResourceKey> = [.volumeLocalizedNameKey, .volumeIsLocalKey]
        guard let urls = FileManager.default.mountedVolumeURLs(includingResourceValuesForKeys: Array(keys),
                                                              options: .skipHiddenVolumes) else { return nil }
        return urls.map { url in
            let values = try? url.resourceValues(forKeys: keys)
            let label = values?.volumeLocalizedName ?? (url.path == "/" ? "Startvolume" : url.lastPathComponent)
            return Drive(url: url, name: label, network: values?.volumeIsLocal == false)
        }.sorted {
            if ($0.id == "/") != ($1.id == "/") { return $0.id == "/" }
            if $0.network != $1.network { return !$0.network }
            return $0.name.localizedStandardCompare($1.name) == .orderedAscending
        }
    }

    public static func contains(_ location: URL, under root: URL) -> Bool {
        location.pathComponents.starts(with: root.pathComponents)
    }
}

extension Drive {
    public var canDisconnect: Bool { network && url.isFileURL && id != "/" }

    public static func networkVolume(at location: URL, in drives: [Drive]) -> Drive? {
        let volume = drives.filter { contains(location, under: $0.url) }
            .max { $0.id.count < $1.id.count }
        return volume?.canDisconnect == true ? volume : nil
    }

    public func usedByCopy(sources: [URL], destination: URL) -> Bool {
        Drive.contains(destination, under: url) || sources.contains { Drive.contains($0, under: url) }
    }

    public func disconnect() async throws {
        try await disconnect(mounted: Self.mounted) { volume in
            try await FileManager.default.unmountVolume(at: volume, options: [.withoutUI])
        }
    }

    // A drive can disappear or be replaced while confirmation is pending.
    func disconnect(mounted: () -> [Drive]?, unmount: (URL) async throws -> Void) async throws {
        guard canDisconnect, mounted()?.contains(self) == true else {
            throw CocoaError(.fileNoSuchFile)
        }
        try await unmount(url)
    }
}
