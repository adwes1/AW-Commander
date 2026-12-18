import SwiftUI
import Core
import QuickLook
import Quartz

@main struct Commander: App {
    var body: some Scene {
        Window("AW-Commander", id: "main") {
            Workspace().frame(minWidth: 800, minHeight: 540)
        }.defaultSize(width: 1100, height: 740)
    }
}

struct Workspace: View {
    @StateObject private var left = Pane()
    @StateObject private var right = Pane(URL(fileURLWithPath: "/Volumes", isDirectory: true))
    @StateObject private var drives = Drives()
    @State private var fromLeft = true
    @State private var windowHeight: CGFloat = 740
    @State private var jobs: [Job] = []
    @State private var queue = Transfers()

    @State private var preview: URL?
    @State private var sidePreview = false
    @State private var disconnecting: Drive?
    @State private var monitor: Any?
    @AppStorage("favorites") private var favorites = Data()
    private let names = ["Hilfe", "Benutzer", "Ansehen", "Bearbeiten", "Kopieren", "Verschieben", "Ordner", "Löschen", "Menü", "Ende"]

    private func panel(_ pane: Pane, isLeft: Bool) -> some View {
        let active = fromLeft == isLeft
        let source = fromLeft ? left : right
        let covered = sidePreview && !active && source.network == nil
        let share = Drive.networkVolume(at: pane.location, in: drives.items)
        return Browser(pane: pane, active: active, share: share, disconnecting: disconnecting,
                       disconnect: disconnect) { fromLeft = isLeft }
            .opacity(covered ? 0 : 1)
            .allowsHitTesting(!covered)
            .accessibilityHidden(covered)
            .overlay {
                if covered {
                    SidePreview(selection: source.loading ? nil : source.navigation.cursor,
                                destination: pane.network == nil ? pane.location : nil) {
                        sidePreview = false
                    }
                }
            }
    }

    private func disconnect(_ drive: Drive) {
        guard disconnecting == nil, drive.canDisconnect else { return }
        if let job = jobs.first(where: { !$0.done && drive.usedByCopy(sources: $0.sources, destination: $0.destination) }) {
            dialog("Netzlaufwerk in Verwendung",
                   "Der Auftrag „\(job.title)“ benötigt „\(drive.name)“. Bitte warte auf den Abschluss oder brich den Auftrag ab.")
            return
        }
        guard dialog("„\(drive.name)“ trennen?", drive.id,
                     choices: ["Abbrechen", "Netzlaufwerk trennen"]) == 1 else { return }
        disconnecting = drive
        if let preview, Drive.contains(preview, under: drive.url) { self.preview = nil }
        if let cursor = (fromLeft ? left : right).navigation.cursor, Drive.contains(cursor, under: drive.url) {
            sidePreview = false
        }
        Task {
            defer { drives.refresh(); disconnecting = nil }
            do { try await drive.disconnect() }
            catch {
                dialog("„\(drive.name)“ konnte nicht getrennt werden",
                       error.localizedDescription + "\n\nSchließe eventuell geöffnete Dateien und versuche es erneut.")
            }
        }
    }

    var body: some View {
        VStack(spacing: 10) {
            HStack(spacing: 10) {
                Places(pane: left, favorites: $favorites, drives: drives.items) { fromLeft = true }
                panel(left, isLeft: true)
                panel(right, isLeft: false)
                Places(pane: right, favorites: $favorites, drives: drives.items) { fromLeft = false }
            }
            HStack {
                if !jobs.isEmpty {
                    Label("Aufträge · \(jobs.count)", systemImage: "list.bullet").font(.headline)
                    Button("Abgeschlossene entfernen") { jobs.removeAll { $0.done } }
                        .buttonStyle(.link)
                }
                Spacer(minLength: 0)
                Toggle(isOn: $sidePreview) {
                    Label("Seitenvorschau", systemImage: "rectangle.split.2x1")
                }
                .toggleStyle(.button)
                .keyboardShortcut("q", modifiers: .control)
                .help("Vorschau im gegenüberliegenden Bereich (Ctrl + Q)")
                .disabled((fromLeft ? left : right).network != nil && !sidePreview)
                Button { fromLeft.toggle() } label: { Image(systemName: "arrow.left.arrow.right") }
                    .help("Kopierrichtung wechseln")
                Text(fromLeft ? "Links → Rechts" : "Rechts → Links").font(.callout)
            }
            if !jobs.isEmpty {
                JobList(jobs: jobs, limit: windowHeight * 0.45)
            }
            HStack(spacing: 3) {
                ForEach(1...10, id: \.self) { key in
                    Button { perform(key) } label: {
                        HStack(spacing: 0) {
                            Text("F\(key)").bold().foregroundStyle(.white).padding(.horizontal, 4)
                            Text(names[key-1]).lineLimit(1).minimumScaleFactor(0.7)
                                .frame(maxWidth: .infinity, minHeight: 28)
                                .foregroundStyle(.black).background(Color(red: 0.39, green: 0.88, blue: 0.91))
                        }.background(Color(red: 0.09, green: 0.12, blue: 0.29))
                        .clipShape(RoundedRectangle(cornerRadius: 4))
                    }.buttonStyle(.plain).help(hint(key))
                }
            }.font(.system(size: 12, weight: .medium))
        }.padding(10)
        .onGeometryChange(for: CGFloat.self) { $0.size.height } action: { windowHeight = $0 }
        .quickLookPreview($preview)
        .onChange(of: drives.items) { old, new in
            let removed = old.filter { drive in !new.contains { $0.id == drive.id } }
            for pane in [left, right] {
                if removed.contains(where: { $0.id != "/" && Drive.contains(pane.location, under: $0.url) }) {
                    let fallback = URL(fileURLWithPath: "/Volumes", isDirectory: true)
                    if pane.network == nil { pane.load(fallback) }
                    else { pane.location = fallback; pane.navigation.clear() }
                } else if pane.location.path == "/Volumes" && !pane.loading {
                    pane.load()
                }
            }
        }
        .onAppear {
            guard monitor == nil else { return }
            monitor = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { event in
                let modifiers = event.modifierFlags.intersection([.command, .option, .control, .shift])
                guard NSApp.modalWindow == nil, let window = NSApp.keyWindow,
                      window.attachedSheet == nil, (window.firstResponder as? NSTextView)?.isEditable != true,
                      let scalar = event.charactersIgnoringModifiers?.unicodeScalars.first else { return event }
                let code = Int(scalar.value)
                let pane = fromLeft ? left : right
                if preview != nil, modifiers.isEmpty, window is QLPreviewPanel || window == NSApp.mainWindow {
                    switch code {
                    case 32, 27, NSF3FunctionKey:
                        if !event.isARepeat { preview = nil }
                        return nil
                    case NSUpArrowFunctionKey, NSDownArrowFunctionKey:
                        if !pane.loading && pane.network == nil {
                            pane.navigation.move(code == NSUpArrowFunctionKey ? -1 : 1, in: pane.ids)
                            preview = pane.navigation.cursor
                        }
                        return nil
                    default: return event
                    }
                }
                guard window == NSApp.mainWindow else { return event }
                if modifiers == [.shift], code == 32, pane.network == nil {
                    if !pane.loading && !event.isARepeat { pane.navigation.toggle(in: pane.ids) }
                    return nil
                }
                guard modifiers.isEmpty else { return event }
                if let list = pane.network {
                    switch code {
                    case NSUpArrowFunctionKey, NSDownArrowFunctionKey:
                        list.move(code == NSUpArrowFunctionKey ? -1 : 1)
                        return nil
                    case NSLeftArrowFunctionKey, 127, 27:
                        if !event.isARepeat { list.back() }
                        return nil
                    case NSRightArrowFunctionKey, 13, 3:
                        if !event.isARepeat { list.open(list.selection) }
                        return nil
                    case NSInsertFunctionKey, NSHelpFunctionKey, 32: return nil
                    default: break
                    }
                }
                switch code {
                case 9:
                    if !event.isARepeat { fromLeft.toggle() }
                case NSUpArrowFunctionKey, NSDownArrowFunctionKey:
                    if !pane.loading { pane.navigation.move(code == NSUpArrowFunctionKey ? -1 : 1, in: pane.ids) }
                case NSLeftArrowFunctionKey, 127:
                    if !event.isARepeat { pane.up() }
                case NSRightArrowFunctionKey, 13, 3:
                    if !event.isARepeat { pane.open(pane.navigation.cursor, foldersOnly: code == NSRightArrowFunctionKey) }
                case 32:
                    if !event.isARepeat && !pane.loading { preview = pane.navigation.cursor }
                case NSInsertFunctionKey, NSHelpFunctionKey:
                    if !pane.loading { pane.navigation.toggle(in: pane.ids) }
                case 27:
                    if sidePreview { sidePreview = false }
                    else if !event.isARepeat { pane.navigation.clear() }
                case NSF1FunctionKey...NSF10FunctionKey:
                    if !event.isARepeat { perform(code - NSF1FunctionKey + 1) }
                default:
                    // Extended Mac keyboards report the Insert position as Help.
                    guard event.keyCode == 114 else { return event }
                    if !pane.loading { pane.navigation.toggle(in: pane.ids) }
                }
                return nil
            }
        }
        .onDisappear {
            if let monitor { NSEvent.removeMonitor(monitor) }
            monitor = nil
        }
    }

    func hint(_ key: Int) -> String {
        ["Hilfe anzeigen", "Benutzermenü mit Favoriten", "Vorschau mit Quick Look (Leertaste)", "In TextEdit bearbeiten",
         "In die andere Ansicht kopieren", "Verschieben oder umbenennen", "Ordner erstellen",
         "In den Papierkorb legen", "Befehlsmenü", "AW-Commander beenden"][key-1]
    }

    @discardableResult
    func dialog(_ title: String, _ detail: String = "", choices: [String] = ["OK"], field: NSTextField? = nil) -> Int {
        let alert = NSAlert()
        alert.messageText = title
        alert.informativeText = detail
        for choice in choices {
            let button = alert.addButton(withTitle: choice)
            if choice == "Abbrechen" { button.keyEquivalent = "\u{1b}" }
        }
        if let field {
            alert.accessoryView = field
            alert.window.initialFirstResponder = field
        }
        return alert.runModal().rawValue - NSApplication.ModalResponse.alertFirstButtonReturn.rawValue
    }

    func menu(_ items: [String]) -> Int? {
        let menu = NSMenu()
        menu.autoenablesItems = false
        let handler = Choice()
        for (index, label) in items.enumerated() {
            let item = menu.addItem(withTitle: label, action: #selector(Choice.pick(_:)), keyEquivalent: "")
            item.tag = index
            item.target = handler
        }
        guard let view = NSApp.mainWindow?.contentView else { return nil }
        menu.popUp(positioning: nil, at: NSPoint(x: 12, y: view.isFlipped ? 10 : view.bounds.height - 10), in: view)
        return handler.index
    }

    func perform(_ key: Int) {
        let source = fromLeft ? left : right
        let target = fromLeft ? right : left
        if (source.network != nil && (2...8).contains(key)) || (target.network != nil && [5, 6].contains(key)) {
            dialog("Bitte zuerst einen Ordner oder eine Freigabe öffnen.")
            return
        }
        let urls = [3, 4].contains(key) ? [source.navigation.cursor].compactMap { $0 }
            : source.navigation.targets.sorted { $0.path < $1.path }
        let folder = source.location
        if let drive = disconnecting, [5, 6, 7, 8].contains(key),
           drive.usedByCopy(sources: urls + [folder], destination: [5, 6].contains(key) ? target.location : folder) {
            dialog("„\(drive.name)“ wird gerade getrennt.")
            return
        }
        if [3,4,5,6,8].contains(key), urls.isEmpty {
            dialog("Bitte zuerst Dateien oder Ordner auswählen.")
            return
        }
        if [3,4].contains(key), urls.count != 1 { dialog("Bitte nur einen Eintrag auswählen."); return }
        if [5,6,7,8].contains(key), source.loading || target.loading { NSSound.beep(); return }
        if [6,8,10].contains(key), jobs.contains(where: { !$0.done }) {
            dialog("Kopieraufträge laufen noch", "Bitte zuerst abschließen oder abbrechen.")
            return
        }
        switch key {
        case 1:
            dialog("AW-Commander", "Tab wechselt die Seite. ↑ ↓ bewegen die Auswahl, ← geht zurück, → öffnet Ordner. Enter öffnet den aktuellen Eintrag.\n\nCtrl + Q schaltet die Seitenvorschau ein oder aus. Tab tauscht die Seiten. Leertaste oder F3 öffnet die große Vorschau. ↑ ↓ wechseln die Datei. Leertaste oder Esc schließt die Vorschau.\n\nEinfügen oder Umschalt + Leertaste markiert und geht weiter. Esc hebt Markierungen auf. F5, F6 und F8 verwenden die markierten Einträge.\n\nÜber + speicherst du Favoriten für beide Seiten. Rechtsklick entfernt einen Favoriten.\n\nKlicke einen Auftrag für die Übertragungsrate an. Je nach Tastatur zusätzlich fn drücken.\n\n" +
                (1...10).map { "F\($0)    " + hint($0) }.joined(separator: "\n"))
        case 2:
            var paths = (try? JSONDecoder().decode([String].self, from: favorites)) ?? []
            let exists = paths.contains(folder.path)
            guard let index = menu([exists ? "Aktuellen Ordner aus Favoriten entfernen" : "Aktuellen Ordner merken", "Benutzerordner", "Laufwerke"] + paths) else { return }
            switch index {
            case 0:
                if exists { paths.removeAll { $0 == folder.path } } else { paths.append(folder.path) }
                favorites = (try? JSONEncoder().encode(paths)) ?? Data()
            case 1: source.load(FileManager.default.homeDirectoryForCurrentUser)
            case 2: source.load(URL(fileURLWithPath: "/Volumes"))
            default: source.load(URL(fileURLWithPath: paths[index-3]))
            }
        case 3: if !source.loading { preview = preview == nil ? urls[0] : nil }
        case 4:
            guard source.rows.first(where: { $0.id == urls[0] })?.folder == false,
                  let editor = NSWorkspace.shared.urlForApplication(withBundleIdentifier: "com.apple.TextEdit")
            else { dialog("Bitte eine Textdatei auswählen."); return }
            NSWorkspace.shared.open(urls, withApplicationAt: editor, configuration: .init()) { _, error in
                if let error { DispatchQueue.main.async { NSApp.presentError(error) } }
            }
        case 5:
            let url = target.location
            guard folder != url else { dialog("Bitte einen anderen Zielordner wählen."); return }
            jobs.append(Job(urls, to: url, queue: queue) {
                for pane in [left, right] where pane.location == url && !pane.loading { pane.load() }
            })
        case 6, 7, 8:
            var operations: [(URL?, URL?)] = []
            if key == 8 {
                guard dialog("In den Papierkorb legen?", urls.prefix(5).map(\.lastPathComponent).joined(separator: "\n") + "\n\n\(urls.count) Einträge",
                             choices: ["Abbrechen", "Papierkorb"]) == 1 else { return }
                operations = urls.map { ($0, nil) }
            } else {
                let field = NSTextField(frame: NSRect(x: 0, y: 0, width: 340, height: 24))
                field.stringValue = key == 7 ? "Neuer Ordner" : urls[0].lastPathComponent
                let single = urls.count == 1 || key == 7
                let options = key == 7 ? ["Erstellen", "Abbrechen"] :
                    (single ? ["Verschieben", "Umbenennen", "Abbrechen"] : ["Verschieben", "Abbrechen"])
                let action = dialog(key == 7 ? "Ordner erstellen" : "Verschieben oder umbenennen",
                    key == 7 ? folder.path : "Verschieben nach \(target.location.path)\nUmbenennen im aktuellen Ordner. Verschieben nur auf demselben Volume.",
                    choices: options, field: single ? field : nil)
                guard action >= 0, action < options.count - 1 else { return }
                let name = field.stringValue
                guard !["", ".", ".."].contains(name), !name.contains("/") else { dialog("Ungültiger Name"); return }
                if key == 7 { operations = [(nil, folder.appendingPathComponent(name))] }
                else {
                    let dest = action == 1 ? folder : target.location
                    operations = urls.map { ($0, dest.appendingPathComponent(single ? name : $0.lastPathComponent)) }
                }
            }
            do {
                for (src, dst) in operations {
                    if let src, let dst {
                        guard renamex_np(src.path, dst.path, UInt32(RENAME_EXCL)) == 0 else {
                            throw NSError(domain: NSPOSIXErrorDomain, code: Int(errno), userInfo: [NSFilePathErrorKey: src.path])
                        }
                    } else if let src { try FileManager.default.trashItem(at: src, resultingItemURL: nil) }
                    else if let dst { try FileManager.default.createDirectory(at: dst, withIntermediateDirectories: false) }
                }
            } catch { NSApp.presentError(error) }
            left.load()
            right.load()
        case 9:
            let keys = [1,2,3,4,5,6,7,8,10]
            if let i = menu(keys.map { "F\($0)    " + hint($0) }) { perform(keys[i]) }
        case 10: NSApp.terminate(nil)
        default: break
        }
    }
}

private final class Choice: NSObject {
    var index: Int?
    @objc func pick(_ sender: NSMenuItem) { index = sender.tag }
}
