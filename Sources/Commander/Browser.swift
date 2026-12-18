import SwiftUI
import Core

func sizeText(_ n: Int64) -> String {
    ByteCountFormatter.string(fromByteCount: n, countStyle: .file)
}

struct Entry: Identifiable {
    let id: URL
    let folder: Bool
    let size: Int64

    static func list(_ url: URL, hidden: Bool) throws -> [Entry] {
        let keys: Set<URLResourceKey> = [.isDirectoryKey, .fileSizeKey]
        return try FileManager.default.contentsOfDirectory(at: url, includingPropertiesForKeys: Array(keys),
            options: hidden ? [] : .skipsHiddenFiles).map { file in
            let values = try? file.resourceValues(forKeys: keys)
            return Entry(id: file, folder: values?.isDirectory == true, size: Int64(values?.fileSize ?? 0))
        }.sorted {
            if $0.folder != $1.folder { return $0.folder }
            return $0.id.lastPathComponent.localizedStandardCompare($1.id.lastPathComponent) == .orderedAscending
        }
    }
}

@MainActor final class Pane: ObservableObject {
    @Published var location: URL
    init(_ url: URL = FileManager.default.homeDirectoryForCurrentUser) { location = url }
    @Published var rows: [Entry] = []
    @Published var navigation = Navigation<URL>()
    private(set) var ids: [URL] = []

    @Published var network: NetworkList?

    func showNetwork() {
        revision += 1
        loading = false
        network?.stop()
        network = NetworkList(self)
    }

    func closeNetwork() {
        network?.stop()
        network = nil
        load()
    }

    func up() {
        guard !loading, location.path != "/" else { return }
        load(location.deletingLastPathComponent().standardizedFileURL)
    }

    func open(_ url: URL?, foldersOnly: Bool = false) {
        guard !loading, let url, let item = rows.first(where: { $0.id == url }) else { return }
        if item.folder { load(url) }
        else if !foldersOnly { NSWorkspace.shared.open(url) }
    }

    @Published var error: String?
    @Published var loading = false
    @Published var hidden = false
    private var revision = 0

    func load(_ url: URL? = nil) {
        if network != nil && url == nil { return }
        revision += 1
        let ticket = revision, path = url ?? location, showHidden = hidden
        loading = true
        Task {
            let result = await Task.detached(priority: .userInitiated) {
                Result { try Entry.list(path, hidden: showHidden) }
            }.value
            guard ticket == revision else { return }
            loading = false
            do {
                rows = try result.get()
                network?.stop()
                network = nil
                ids = rows.map(\.id)
                navigation.reload(ids, sameFolder: path == location, returningTo: location)
                location = path
            } catch { self.error = error.localizedDescription }
        }
    }
}

struct Browser: View {
    @ObservedObject var pane: Pane
    let active: Bool
    let share: Drive?
    let disconnecting: Drive?
    let disconnect: (Drive) -> Void
    let activate: () -> Void
    @FocusState private var focused: Bool

    var body: some View {
        Group {
            if let network = pane.network {
                NetworkView(list: network, active: active, activate: activate)
            } else {
                files
            }
        }
        .background(Color(nsColor: .controlBackgroundColor))
        .clipShape(RoundedRectangle(cornerRadius: 9))
        .overlay(RoundedRectangle(cornerRadius: 9).stroke(active ? Color.indigo : .secondary.opacity(0.25)))
        .simultaneousGesture(TapGesture().onEnded { activate() })
        .alert("Ordner nicht lesbar", isPresented: Binding(get: { pane.error != nil }, set: { _ in pane.error = nil })) {
            Button("OK") {}
        } message: { Text(pane.error ?? "") }
        .onAppear { pane.load() }
    }

    private var files: some View {
        VStack(spacing: 0) {
            HStack(spacing: 10) {
                Button { pane.up() } label: {
                    Image(systemName: "arrow.up")
                }.disabled(pane.location.path == "/").help("Übergeordneter Ordner")
                Button {
                    let panel = NSOpenPanel()
                    panel.canChooseFiles = false
                    panel.canChooseDirectories = true
                    panel.directoryURL = pane.location
                    if panel.runModal() == .OK, let url = panel.url { pane.load(url) }
                } label: {
                    HStack {
                        Text(pane.location.path).lineLimit(1).truncationMode(.head)
                        Spacer(minLength: 0)
                        Image(systemName: "chevron.down").font(.caption)
                    }
                }.help("Ordner wählen")
                Button { pane.hidden.toggle(); pane.load() } label: {
                    Image(systemName: pane.hidden ? "eye" : "eye.slash")
                }.help("Versteckte Dateien ein-/ausblenden")
                Button {
                    if let share { disconnect(share) }
                } label: {
                    Image(systemName: "eject.fill")
                        .opacity(share == nil || disconnecting != nil ? 0.4 : 1)
                }
                .disabled(share == nil || pane.loading || disconnecting != nil)
                .accessibilityLabel("Netzlaufwerk trennen")
                .help(share.map { "„\($0.name)“ trennen" } ?? "Kein Netzlaufwerk geöffnet")
                Button { pane.load() } label: { Image(systemName: "arrow.clockwise") }
                    .help("Aktualisieren")
            }
            .buttonStyle(.plain).padding(10)
            .foregroundStyle(active ? Color.white : Color.primary)
            .background(active ? Color.indigo : Color.secondary.opacity(0.1))
            ScrollViewReader { proxy in
                Table(pane.rows, selection: Binding(get: { pane.navigation.selected }, set: { ids in
                    guard ids != pane.navigation.selected else { return }
                    pane.navigation.select(ids)
                    if !ids.isEmpty { activate() }
                })) {
                    TableColumn("Name") { item in
                        HStack {
                            if pane.navigation.marks.contains(item.id) {
                                Image(systemName: "checkmark.circle.fill").foregroundStyle(.orange)
                                    .accessibilityLabel("Markiert")
                            }
                            Image(systemName: item.folder ? "folder.fill" : "doc")
                                .foregroundStyle(item.folder ? Color.cyan : Color.secondary)
                                .frame(width: 17)
                            Text(item.id.lastPathComponent).lineLimit(1).truncationMode(.middle)
                        }
                    }
                    TableColumn("Größe") { item in
                        Text(item.folder ? "—" : sizeText(item.size)).monospacedDigit()
                            .frame(maxWidth: .infinity, alignment: .trailing)
                    }.width(85)
                }
                .contextMenu(forSelectionType: URL.self) { _ in } primaryAction: { urls in
                    activate()
                    if urls.count == 1 { pane.open(urls.first) }
                }
                .overlay {
                    if pane.loading { ProgressView().controlSize(.small) }
                    else if pane.rows.isEmpty { Text("Leerer Ordner").foregroundStyle(.secondary) }
                }
                .focused($focused)
                .onChange(of: active, initial: true) { _, value in focused = value }
                .onChange(of: pane.navigation.cursor) { _, id in
                    if let id { proxy.scrollTo(id) }
                }
            }
            Divider()
            HStack {
                Text("\(pane.rows.count) Einträge")
                Spacer()
                if pane.navigation.marks.isEmpty {
                    Text("\(pane.navigation.selected.count) ausgewählt")
                } else {
                    Text("\(pane.navigation.marks.count) markiert").bold()
                }
            }.font(.caption).foregroundStyle(.secondary).padding(8)
        }
    }
}
