import SwiftUI
import Core

private struct Place: Identifiable {
    let name: String
    let icon: String
    let url: URL
    var id: String { url.path }

    static let system: [Place] = {
        let home = FileManager.default.homeDirectoryForCurrentUser
        func user(_ name: String, _ symbol: String, _ path: String) -> Place {
            Place(name: name, icon: symbol, url: home.appendingPathComponent(path, isDirectory: true))
        }
        return [
            Place(name: "Benutzerordner", icon: "house.fill", url: home),
            user("Schreibtisch", "desktopcomputer", "Desktop"),
            user("Dokumente", "doc.text.fill", "Documents"),
            user("Downloads", "arrow.down.circle.fill", "Downloads"),
            user("Bilder", "photo.fill", "Pictures"),
            user("Musik", "music.note", "Music"),
            user("Filme", "film.fill", "Movies"),
            Place(name: "Programme", icon: "square.grid.2x2.fill", url: URL(fileURLWithPath: "/Applications", isDirectory: true)),
            Place(name: "Laufwerke und Netzwerkfreigaben", icon: "square.stack.3d.up.fill",
                  url: URL(fileURLWithPath: "/Volumes", isDirectory: true))
        ]
    }()
}

struct Places: View {
    @ObservedObject var pane: Pane
    @Binding var favorites: Data
    let drives: [Drive]
    let activate: () -> Void
    @State private var hovered: String?

    private var paths: [String] {
        get { (try? JSONDecoder().decode([String].self, from: favorites)) ?? [] }
        nonmutating set { favorites = (try? JSONEncoder().encode(newValue)) ?? favorites }
    }

    private func choose() {
        let panel = NSOpenPanel()
        panel.title = "Favoriten hinzufügen"
        panel.prompt = "Hinzufügen"
        panel.canChooseDirectories = true
        panel.canChooseFiles = false
        panel.allowsMultipleSelection = true
        panel.directoryURL = pane.location
        if panel.runModal() == .OK {
            var updated = paths
            for url in panel.urls where !updated.contains(url.path) { updated.append(url.path) }
            paths = updated
        }
    }

    private func shortcut(_ item: Place, favorite: Bool = false, drive: Bool = false) -> some View {
        let labeled = favorite || drive
        let key = (favorite ? "fav" : drive ? "drive" : "sys") + item.id
        let current = pane.network == nil && pane.location.path == item.id
        return Button {
            activate()
            pane.load(item.url)
        } label: {
            VStack(spacing: 2) {
                Image(systemName: item.icon)
                    .font(.system(size: 16, weight: .medium))
                    .foregroundStyle(current ? Color.white : (favorite ? .orange : drive ? .teal : .indigo))
                if labeled {
                    Text(item.name).font(.system(size: 10, weight: .medium))
                        .lineLimit(1).truncationMode(.tail).frame(width: 42)
                        .foregroundStyle(current ? Color.white : .primary)
                }
            }
            .frame(width: 44, height: labeled ? 42 : 31)
            .background(current ? Color.indigo : (hovered == key ? Color.secondary.opacity(0.17) : .clear),
                        in: RoundedRectangle(cornerRadius: 7))
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .onHover { inside in hovered = inside ? key : nil }
        .help(drive ? item.name + " · " + item.id : favorite ? item.id : item.name)
        .accessibilityLabel(favorite ? "Favorit " + item.name : item.name)
    }

    var body: some View {
        ScrollView {
            VStack(spacing: 3) {
                ForEach(Place.system) { item in shortcut(item) }
                Divider().padding(.vertical, 4)
                Button {
                    activate()
                    pane.showNetwork()
                } label: {
                    Image(systemName: "network").font(.system(size: 18, weight: .medium))
                        .foregroundStyle(pane.network == nil ? Color.teal : .white).frame(width: 44, height: 31)
                        .background(pane.network == nil ? Color.clear : .indigo, in: RoundedRectangle(cornerRadius: 7))
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityLabel("Netzwerk").help("SMB-Server und Freigaben durchsuchen")
                ForEach(drives) { drive in
                    let symbol = drive.network ? "externaldrive.connected.to.line.below.fill" :
                        (drive.id == "/" ? "internaldrive.fill" : "externaldrive.fill")
                    shortcut(Place(name: drive.name, icon: symbol, url: drive.url), drive: true)
                }
                Divider().padding(.vertical, 4)
                Menu {
                    Button("Aktuellen Ordner hinzufügen") { paths.append(pane.location.path) }
                        .disabled(paths.contains(pane.location.path) || pane.loading || pane.network != nil)
                    Button("Ordner auswählen …") { choose() }
                } label: {
                    Image(systemName: "plus.circle.fill").font(.system(size: 19))
                        .foregroundStyle(.indigo).frame(width: 44, height: 31)
                        .contentShape(Rectangle())
                }
                .menuStyle(.borderlessButton).menuIndicator(.hidden).fixedSize()
                .accessibilityLabel("Favoriten hinzufügen").help("Favoriten hinzufügen")
                ForEach(paths, id: \.self) { path in
                    let url = URL(fileURLWithPath: path, isDirectory: true)
                    shortcut(Place(name: url.lastPathComponent, icon: "folder.fill", url: url), favorite: true)
                        .contextMenu {
                            Button("Aus Favoriten entfernen") { paths.removeAll { $0 == path } }
                        }
                }
            }.padding(.vertical, 5).frame(width: 50)
        }
        .scrollIndicators(.hidden)
        .frame(width: 50)
        .background(.quaternary, in: RoundedRectangle(cornerRadius: 10))
    }
}
