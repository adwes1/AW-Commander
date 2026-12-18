import Foundation
import NetFS

public enum SMB {
    public static func address(_ input: String) -> URL? {
        let text = input.trimmingCharacters(in: .whitespacesAndNewlines)
        let full = text.contains("://") ? text : "smb://" + text
        guard let parts = URLComponents(string: full), parts.scheme?.lowercased() == "smb",
              let host = parts.host, !host.isEmpty, parts.user == nil, parts.password == nil,
              parts.query == nil, parts.fragment == nil, parts.port == nil,
              host.rangeOfCharacter(from: .whitespacesAndNewlines) == nil,
              !host.contains("/"), !host.contains("@"), !host.contains("\\"),
              parts.path.split(separator: "/").count <= 1,
              !["/.", "/.."].contains(parts.path) else { return nil }
        return parts.url
    }

    // smbutil pads the share name to at least 48 UTF-8 bytes, then the type to 8.
    public static func diskShares(_ text: String) -> [String] {
        let marker = Array("Disk    ".utf8)
        return text.split(separator: "\n").compactMap { line -> String? in
            let bytes = Array(line.utf8)
            guard bytes.count >= 48 + marker.count,
                  let start = (48...(bytes.count - marker.count)).first(where: {
                      bytes[$0...].starts(with: marker)
                  }) else { return nil }
            if start > 48 && ["Printer", "IPC", "Comm"].contains(String(decoding: bytes[48..<56], as: UTF8.self).trimmingCharacters(in: .whitespaces)) { return nil }
            let name = String(decoding: bytes[..<start], as: UTF8.self).trimmingCharacters(in: .whitespaces)
            guard !["", ".", ".."].contains(name), !name.contains("/") else { return nil }
            return name
        }
    }

    public static func list(_ server: URL) throws -> [String] {
        guard let host = server.host, address(server.absoluteString) != nil else { throw URLError(.badURL) }
        let process = Process()
        let pipe = Pipe()
        process.executableURL = URL(fileURLWithPath: "/usr/bin/smbutil")
        process.arguments = ["view", "-N", "//" + host]
        process.standardOutput = pipe
        process.standardError = FileHandle.nullDevice
        process.standardInput = FileHandle.nullDevice
        try process.run()
        DispatchQueue.global().asyncAfter(deadline: .now() + 20) { [weak process] in
            if let process, process.isRunning { process.terminate() }
        }
        let output = pipe.fileHandleForReading.readDataToEndOfFile()
        process.waitUntilExit()
        guard process.terminationStatus == 0 else { throw URLError(.cannotConnectToHost) }
        return diskShares(String(decoding: output, as: UTF8.self))
    }

    public static func mount(_ url: URL) throws -> URL {
        guard address(url.absoluteString) != nil else { throw URLError(.badURL) }
        var result: Unmanaged<CFArray>?
        let status = NetFSMountURLSync(url as CFURL, nil, nil, nil, nil, nil, &result)
        let paths = result?.takeRetainedValue() as? [String]
        if status == -128 { throw CancellationError() }
        if let first = paths?.first, first.hasPrefix("/") { return URL(fileURLWithPath: first, isDirectory: true) }
        if let path = connected().first(where: { $0.remote == url })?.local { return path }
        throw NSError(domain: status > 0 ? NSPOSIXErrorDomain : NSOSStatusErrorDomain, code: Int(status))
    }

    public static func connected() -> [(remote: URL, local: URL)] {
        let key = URLResourceKey.volumeURLForRemountingKey
        let volumes = FileManager.default.mountedVolumeURLs(includingResourceValuesForKeys: [key], options: .skipHiddenVolumes) ?? []
        return volumes.compactMap { local in
            guard let remote = try? local.resourceValues(forKeys: [key]).volumeURLForRemounting,
                  remote.scheme?.lowercased() == "smb", let host = remote.host,
                  let server = address(host), let name = remote.path.split(separator: "/").first else { return nil }
            return (server.appendingPathComponent(String(name), isDirectory: false), local)
        }
    }
}
