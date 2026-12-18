import SwiftUI
import Quartz
import Core

private struct EmbeddedQuickLook: NSViewRepresentable {
    let url: URL

    func makeNSView(context: Context) -> QLPreviewView {
        let view = QLPreviewView(frame: .zero, style: .normal)!
        view.shouldCloseWithWindow = false
        view.autostarts = false
        return view
    }

    func updateNSView(_ view: QLPreviewView, context: Context) {
        guard (view.previewItem as? NSURL) != url as NSURL else { return }
        view.previewItem = url as NSURL
    }

    static func dismantleNSView(_ view: QLPreviewView, coordinator: ()) {
        view.close()
    }
}

struct SidePreview: View {
    let selection: URL?
    let destination: URL?
    let close: () -> Void
    @State private var displayed: URL?
    @State private var photo: PhotoInfo?
    @AppStorage("showEXIF") private var showEXIF = true

    var body: some View {
        VStack(spacing: 0) {
            HStack {
                Image(systemName: "eye")
                Text(selection?.lastPathComponent ?? "Vorschau")
                    .fontWeight(.medium).lineLimit(1).truncationMode(.middle)
                Spacer()
                Button(action: close) { Image(systemName: "xmark.circle.fill") }
                    .buttonStyle(.plain).help("Seitenvorschau schließen (Esc)")
            }.padding(10).background(Color.indigo.opacity(0.13))
            ZStack {
                if let displayed {
                    EmbeddedQuickLook(url: displayed)
                        .opacity(displayed == selection ? 1 : 0)
                }
                if selection == nil {
                    Label("Keine Datei ausgewählt", systemImage: "doc")
                        .foregroundStyle(.secondary)
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .clipped()
            if let photo, displayed == selection {
                Divider()
                DisclosureGroup(isExpanded: $showEXIF) {
                    VStack(alignment: .leading, spacing: 4) {
                        if !photo.camera.isEmpty { Text(photo.camera).fontWeight(.medium).help(photo.camera) }
                        if !photo.lens.isEmpty { Text(photo.lens).help(photo.lens) }
                        HStack {
                            Text(photo.captured)
                            Spacer(minLength: 4)
                            Text(photo.dimensions)
                        }.foregroundStyle(.secondary).font(.caption)
                    }
                    .lineLimit(1).truncationMode(.middle).textSelection(.enabled)
                    .padding(.top, 3)
                } label: {
                    HStack {
                        Text("EXIF").font(.caption.bold()).foregroundStyle(.secondary)
                        Spacer(minLength: 4)
                        Text(photo.settings.joined(separator: "  ·  "))
                            .monospacedDigit().fontWeight(.medium).lineLimit(1).minimumScaleFactor(0.75)
                    }
                }
                .font(.callout).padding(.horizontal, 10).padding(.vertical, 7)
            }
            Divider()
            Label(destination.map { "Ziel  " + $0.path } ?? "Netzwerk · Kein Zielordner", systemImage: "folder")
                .lineLimit(1).truncationMode(.head).font(.caption).foregroundStyle(.secondary)
                .frame(maxWidth: .infinity, alignment: .leading).padding(8)
        }
        .background(Color(nsColor: .controlBackgroundColor))
        .clipShape(RoundedRectangle(cornerRadius: 9))
        .overlay(RoundedRectangle(cornerRadius: 9).stroke(.secondary.opacity(0.25)))
        .task(id: selection) {
            // Avoid starting a new remote preview for every row during key repeat.
            if selection != nil && displayed != nil {
                do { try await Task.sleep(for: .milliseconds(75)) } catch { return }
            }
            guard !Task.isCancelled else { return }
            photo = nil
            displayed = selection
            guard let selection else { return }
            let reader = Task.detached(priority: .utility) { PhotoInfo.read(selection) }
            let result = await withTaskCancellationHandler(operation: { await reader.value },
                                                          onCancel: { reader.cancel() })
            if !Task.isCancelled && displayed == selection { photo = result }
        }
    }
}
