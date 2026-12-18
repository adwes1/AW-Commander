import SwiftUI
import Core

struct NetworkRow: Identifiable {
    let name: String
    let address: URL?
    let local: URL?
    var id: String { address?.absoluteString ?? "bonjour:" + name }
}

@MainActor final class NetworkList: NSObject, ObservableObject, @MainActor NetServiceBrowserDelegate, @MainActor NetServiceDelegate {
    @Published var rows: [NetworkRow] = []
    @Published var selection: String?
    @Published var server: URL?
    @Published var busy = false
    @Published var message = ""
    @Published var input = ""
    weak var pane: Pane?
    private let browser = NetServiceBrowser()
    private var services: [String: NetService] = [:]
    private var resolving: NetService?
    private var mounts: [(remote: URL, local: URL)] = []
    private var shares: [String] = []
    private var manual = Set<URL>()
    private var revision = 0
    private var mountRevision = 0
    private var discoveryError = ""

    init(_ pane: Pane) {
        self.pane = pane
        super.init()
        browser.delegate = self
        browser.searchForServices(ofType: "_smb._tcp.", inDomain: "local.")
        updateMounts()
    }

    func stop() {
        revision += 1
        resolving?.stop()
        browser.stop()
    }

    func updateMounts() {
        mountRevision += 1
        let ticket = mountRevision
        Task {
            let result = await Task.detached(priority: .utility) { SMB.connected() }.value
            guard ticket == mountRevision else { return }
            mounts = result
            rebuild()
        }
    }

    func netServiceBrowser(_ browser: NetServiceBrowser, didFind service: NetService, moreComing: Bool) {
        services[service.name] = service
        if !moreComing { rebuild() }
    }

    func netServiceBrowser(_ browser: NetServiceBrowser, didRemove service: NetService, moreComing: Bool) {
        services.removeValue(forKey: service.name)
        if !moreComing { rebuild() }
    }

    func netServiceBrowser(_ browser: NetServiceBrowser, didNotSearch errorDict: [String: NSNumber]) {
        discoveryError = "Bonjour nicht verfügbar. Lokales Netzwerk in den Systemeinstellungen prüfen."
        if server == nil { message = discoveryError }
    }

    func netServiceDidResolveAddress(_ sender: NetService) {
        guard sender === resolving else { return }
        guard let host = sender.hostName, let url = SMB.address(host.trimmingCharacters(in: CharacterSet(charactersIn: "."))) else {
            resolutionFailed()
            return
        }
        resolving = nil
        show(url)
    }

    func netService(_ sender: NetService, didNotResolve errorDict: [String: NSNumber]) {
        if sender === resolving { resolutionFailed() }
    }

    private func resolutionFailed() {
        resolving = nil
        busy = false
        message = "Server nicht erreichbar. Hostname oder IP-Adresse eingeben."
    }

    private func rebuild() {
        var result: [NetworkRow] = []
        if let server {
            let mounted = mounts.filter { $0.remote.host?.lowercased() == server.host?.lowercased() }
            for name in Set(shares + mounted.map { $0.remote.lastPathComponent }) {
                let url = server.appendingPathComponent(name, isDirectory: false)
                let path = mounted.first { $0.remote.lastPathComponent == name }?.local
                result.append(NetworkRow(name: name, address: url, local: path))
            }
        } else {
            var known = manual
            for mount in mounts {
                if let host = mount.remote.host, let url = SMB.address(host) { known.insert(url) }
            }
            for url in known {
                result.append(NetworkRow(name: url.host ?? url.absoluteString, address: url, local: nil))
            }
            for name in services.keys where !known.contains(where: {
                $0.host?.lowercased() == name.lowercased() + ".local"
            }) {
                result.append(NetworkRow(name: name, address: nil, local: nil))
            }
        }
        rows = result.sorted { $0.name.localizedStandardCompare($1.name) == .orderedAscending }
        if !rows.contains(where: { $0.id == selection }) { selection = rows.first?.id }
    }

    func move(_ step: Int) {
        guard !rows.isEmpty else { return }
        let index = rows.firstIndex { $0.id == selection } ?? 0
        selection = rows[min(rows.count - 1, max(0, index + step))].id
    }

    func back() {
        revision += 1
        resolving?.stop()
        resolving = nil
        busy = false
        if server != nil {
            server = nil
            shares = []
            message = discoveryError
            rebuild()
        } else {
            pane?.closeNetwork()
        }
    }

    func open(_ id: String?) {
        guard !busy, let row = rows.first(where: { $0.id == id }) else { return }
        if let local = row.local { pane?.load(local) }
        else if let url = row.address {
            if server == nil { show(url) } else { connect(url) }
        } else if let service = services[row.name] {
            message = ""
            busy = true
            resolving = service
            service.delegate = self
            service.resolve(withTimeout: 8)
        }
    }

    func submit() {
        guard !busy else { return }
        guard let url = SMB.address(input), let host = url.host, let base = SMB.address(host) else {
            message = "Host oder smb://Server/Freigabe ohne Zugangsdaten eingeben."
            return
        }
        input = ""
        manual.insert(base)
        if url.lastPathComponent.isEmpty || url.path == "/" { show(base) }
        else { connect(url) }
    }

    func show(_ url: URL) {
        revision += 1
        let ticket = revision
        server = url
        busy = true
        message = ""
        shares = []
        rebuild()
        Task {
            let result = await Task.detached(priority: .userInitiated) { try? SMB.list(url) }.value
            guard revision == ticket else { return }
            shares = result ?? []
            busy = false
            rebuild()
            if result == nil { message = "Freigaben nicht abrufbar. Bitte anmelden oder die Serveradresse prüfen." }
            else if rows.isEmpty { message = "Keine sichtbaren Freigaben. Anmeldung prüfen." }
        }
    }

    func connect(_ url: URL) {
        guard !busy else { return }
        revision += 1
        let ticket = revision
        busy = true
        message = ""
        Task {
            let result = await Task.detached(priority: .userInitiated) { Result { try SMB.mount(url) } }.value
            guard revision == ticket else { return }
            busy = false
            do {
                let path = try result.get()
                pane?.load(path)
            } catch is CancellationError {
                message = "Verbindung abgebrochen."
            } catch {
                message = "Verbindung fehlgeschlagen. " + error.localizedDescription
            }
        }
    }
}

struct NetworkView: View {
    @ObservedObject var list: NetworkList
    let active: Bool
    let activate: () -> Void
    @FocusState private var addressFocused: Bool

    var body: some View {
        VStack(spacing: 0) {
            HStack {
                Button { list.back() } label: { Image(systemName: "arrow.left") }.help("Zurück")
                Label(list.server?.host ?? "Netzwerk", systemImage: list.server == nil ? "network" : "server.rack")
                    .lineLimit(1)
                Spacer()
                if list.busy { ProgressView().controlSize(.small) }
                if let server = list.server {
                    Button("Anmelden …") { list.connect(server) }.disabled(list.busy)
                }
                Button {
                    if let server = list.server { list.show(server) }
                    else { list.pane?.showNetwork() }
                } label: { Image(systemName: "arrow.clockwise") }.disabled(list.busy)
            }.buttonStyle(.plain).padding(10)
                .foregroundStyle(active ? Color.white : .primary)
                .background(active ? Color.indigo : Color.secondary.opacity(0.1))
            HStack {
                TextField("Server, IP oder smb://Server/Freigabe", text: $list.input)
                    .focused($addressFocused).onSubmit { addressFocused = false; list.submit() }
                Button { addressFocused = false; list.submit() } label: { Image(systemName: "arrow.right.circle.fill") }
                    .disabled(list.input.isEmpty || list.busy).help("Adresse öffnen")
            }.padding(8)
            ScrollViewReader { proxy in
                Table(list.rows, selection: $list.selection) {
                    TableColumn(list.server == nil ? "Server" : "Freigabe") { row in
                        Label(row.name, systemImage: list.server == nil ? "server.rack" : "folder.fill")
                            .lineLimit(1).help(row.address?.absoluteString ?? row.name)
                    }
                    TableColumn("Status") { row in
                        Text(row.local != nil ? "Verbunden" : row.address == nil ? "Bonjour" : "SMB")
                            .foregroundStyle(row.local == nil ? Color.secondary : .teal)
                    }.width(80)
                }
                .contextMenu(forSelectionType: String.self) { _ in } primaryAction: { ids in
                    activate()
                    list.open(ids.first)
                }
                .onChange(of: list.selection) { _, id in if let id { proxy.scrollTo(id) } }
                .overlay {
                    if list.rows.isEmpty {
                        Text(list.busy ? "Verbindung wird aufgebaut …" : list.server == nil ? "Suche nach SMB-Servern …" : "Keine Freigaben")
                            .foregroundStyle(.secondary).allowsHitTesting(false)
                    }
                }
            }
            Divider()
            Text(list.message.isEmpty ? "Doppelklick oder Enter zum Öffnen" : list.message)
                .font(.caption).foregroundStyle(list.message.isEmpty ? Color.secondary : .orange)
                .frame(maxWidth: .infinity, alignment: .leading).padding(8)
        }
        .onChange(of: active) { _, on in if !on { addressFocused = false } }
        .onReceive(NSWorkspace.shared.notificationCenter.publisher(for: NSWorkspace.didMountNotification)) { _ in list.updateMounts() }
        .onReceive(NSWorkspace.shared.notificationCenter.publisher(for: NSWorkspace.didUnmountNotification)) { _ in list.updateMounts() }
    }
}
