import SwiftUI
import Core

@MainActor final class Job: ObservableObject, Identifiable {
    let id = UUID()
    let title: String
    private(set) var sources: [URL]
    let destination: URL
    let stop = Progress(totalUnitCount: 1)
    @Published var status = "Wartet"
    @Published var done = false
    @Published var stats = TransferStats()
    @Published var history = RateHistory()
    @Published var failure: String?
    var success: Bool { done && failure == nil && status == "Fertig" }
    var amount: Int64 { done ? stats.committed : stats.processed }
    var fraction: Double {
        if success { return 1 }
        guard let total = stats.total, total > 0 else { return 0 }
        return min(0.999, Double(amount) / Double(total))
    }

    init(_ sources: [URL], to folder: URL, queue: Transfers, refresh: @escaping () -> Void) {
        title = sources.count == 1 ? sources[0].lastPathComponent : "\(sources.count) Einträge"
        self.sources = sources
        destination = folder
        queue.enqueue(sources, to: folder, cancelled: { [stop] in stop.isCancelled }) { data, error, finished in
            let now = ProcessInfo.processInfo.systemUptime
            DispatchQueue.main.async { [self] in
                if data.total != nil && (!finished || data.bytes != stats.bytes) {
                    history.record(bytes: data.bytes, time: now)
                }
                stats = data
                done = finished
                status = data.total == nil ? "Größe wird ermittelt …" : "Kopiert"
                if finished { status = "Fertig" }
                if error is CancellationError { status = "Abgebrochen" }
                else if let error { failure = error.localizedDescription; status = "Fehler" }
                if finished { self.sources = []; refresh() }
            }
        }
    }
}

private func speed(_ value: Double) -> String {
    String(format: "%.1f MB/s", value / 1e6)
}

private struct RateGraph: View {
    let history: RateHistory
    let done: Bool
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        TimelineView(.animation(minimumInterval: 1.0 / 30, paused: done || reduceMotion || history.peak == 0)) { _ in
            Canvas { context, size in
                let h = size.height, w = size.width
                var grid = Path()
                for y in [0.25, 0.5, 0.75, 1.0] {
                    grid.move(to: CGPoint(x: 0, y: y * h))
                    grid.addLine(to: CGPoint(x: w, y: y * h))
                }
                context.stroke(grid, with: .color(.secondary.opacity(0.2)))
                guard let last = history.samples.last, history.scale > 0 else { return }
                // Render one sample behind so the next segment enters continuously.
                // Keep the last reading visible if an I/O call stalls.
                let end = done || reduceMotion ? last.time : min(last.time, ProcessInfo.processInfo.systemUptime - 0.15)
                let start = end - RateHistory.window
                func point(_ sample: RateHistory.Sample) -> CGPoint {
                    CGPoint(x: (sample.time - start) * w / RateHistory.window,
                            y: h * (1 - 0.90 * sample.speed / history.scale))
                }
                var path = Path()
                var prior = point(history.samples[0])
                path.move(to: prior)
                for sample in history.samples.dropFirst() {
                    let p = point(sample)
                    let mid = (prior.x + p.x) / 2
                    path.addCurve(to: p, control1: CGPoint(x: mid, y: prior.y), control2: CGPoint(x: mid, y: p.y))
                    prior = p
                }
                context.stroke(path, with: .color(.teal), lineWidth: 2)
                path.addLine(to: CGPoint(x: prior.x, y: h))
                path.addLine(to: CGPoint(x: point(history.samples[0]).x, y: h))
                context.fill(path, with: .linearGradient(Gradient(colors: [.teal.opacity(0.38), .teal.opacity(0.04)]),
                                                       startPoint: .zero, endPoint: CGPoint(x: 0, y: h)))
            }
        }
        .frame(height: 86)
        .background(.quaternary)
        .clipShape(RoundedRectangle(cornerRadius: 5))
    }
}

struct JobRow: View {
    @ObservedObject var job: Job
    @State private var expanded = false

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack {
                Button { withAnimation(.easeInOut(duration: 0.2)) { expanded.toggle() } } label: {
                    HStack {
                        Image(systemName: expanded ? "chevron.down" : "chevron.right").frame(width: 14)
                        Text(job.title).fontWeight(.medium)
                        Image(systemName: "arrow.right").foregroundStyle(.secondary)
                        Text(job.destination.lastPathComponent).foregroundStyle(.secondary)
                        Spacer()
                        if !job.done, let rate = job.history.samples.last {
                            Text(speed(rate.speed)).monospacedDigit().foregroundStyle(.teal)
                        }
                        Text(job.status).foregroundStyle(job.failure == nil ? Color.primary : .red)
                    }.lineLimit(1).truncationMode(.middle).contentShape(Rectangle())
                }.buttonStyle(.plain)
                if !job.done {
                    Button { job.stop.cancel() } label: { Image(systemName: "xmark.circle") }
                        .buttonStyle(.plain).help("Abbrechen")
                }
            }
            if let total = job.stats.total {
                HStack(spacing: 10) {
                    Text("\(Int(job.fraction * 100)) %").fontWeight(.semibold).frame(width: 45, alignment: .trailing)
                    ProgressView(value: job.fraction).progressViewStyle(.linear)
                        .tint(job.failure == nil ? .teal : .red)
                        .animation(.linear(duration: 0.1), value: job.fraction)
                    Text("\(sizeText(job.amount)) von \(sizeText(total))")
                    Text("Übrig \(sizeText(max(0, total - job.amount)))").foregroundStyle(.secondary)
                }.font(.caption).monospacedDigit().lineLimit(1)
            }
            if expanded {
                HStack {
                    Text(job.stats.current).lineLimit(1).truncationMode(.middle)
                    Image(systemName: "arrow.right")
                    Text(job.destination.path).lineLimit(1).truncationMode(.head)
                    Spacer()
                    if job.stats.cloned > 0 { Text("\(sizeText(job.stats.cloned)) geklont") }
                }.foregroundStyle(.secondary)
                if let failure = job.failure { Text(failure).foregroundStyle(.red).textSelection(.enabled) }
                HStack {
                    Text("Übertragungsrate · 30 s")
                    Spacer()
                    Text("Spitze  " + speed(job.history.peak)).monospacedDigit()
                }.font(.caption).foregroundStyle(.secondary)
                RateGraph(history: job.history, done: job.done)
                    .overlay {
                        if job.history.peak == 0 {
                            Text(job.stats.cloned > 0 ? "Klon ohne Datenübertragung" : "Noch keine Messwerte")
                        }
                    }
            }
        }.font(.callout).padding(9).background(.background, in: RoundedRectangle(cornerRadius: 8))
    }
}

struct JobList: View {
    let jobs: [Job]
    let limit: CGFloat
    @State private var contentHeight: CGFloat = 1

    var body: some View {
        ScrollView {
            VStack(spacing: 5) { ForEach(jobs) { JobRow(job: $0) } }
                .onGeometryChange(for: CGFloat.self) { $0.size.height } action: { contentHeight = $0 }
        }
        .scrollBounceBehavior(.basedOnSize)
        .frame(height: min(limit, contentHeight))
        .animation(.easeInOut(duration: 0.2), value: contentHeight)
    }
}
