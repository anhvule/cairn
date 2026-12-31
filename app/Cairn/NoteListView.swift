import CairnCore
import PhotosUI
import SwiftUI
import UniformTypeIdentifiers

private struct AskRoute: Hashable {}
private struct AdvancedRoute: Hashable {}
private struct BenchmarkRoute: Hashable {}
private struct PrivacyRoute: Hashable {}

struct NoteListView: View {
    let engine: CairnEngine

    @Environment(\.scenePhase) private var scenePhase
    @State private var draft = ""
    @State private var captureError: String?
    @State private var isRecording = false
    @State private var isImporting = false
    @State private var tag: String?
    @State private var path = NavigationPath()
    @State private var ask = AskSession {
        AccessibilityNotification.Announcement($0).post()
    }
    @State private var searchQuery = ""
    @State private var searchResults: [SearchResult] = []
    @State private var searchTask: Task<Void, Never>?
    @State private var photo: PhotosPickerItem?
    @State private var showScanner = false

    private var shownNotes: [Note] {
        tag.map(engine.notes(tagged:)) ?? engine.notes
    }

    private var isSearching: Bool {
        !searchQuery.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
    }

    var body: some View {
        NavigationStack(path: $path) {
            List {
                Section {
                    TextField("New note", text: $draft)
                        .submitLabel(.done)
                        .onSubmit(capture)
                        .accessibilityLabel("New note")
                        .accessibilityIdentifier("capture-field")
                    Button("Record a voice note", systemImage: "mic") {
                        isRecording = true
                    }
                    .accessibilityLabel("Record a voice note")
                    .accessibilityIdentifier("record-button")
                    Button("Import audio", systemImage: "square.and.arrow.down") {
                        isImporting = true
                    }
                    .accessibilityLabel("Import audio")
                    .accessibilityIdentifier("import-button")
                    if let captureError {
                        Text(captureError)
                            .font(.footnote)
                            .foregroundStyle(Color.readableError)
                    }
                }
                if let notice = engine.availability.notice {
                    Section {
                        AvailabilityNoticeView(notice: notice)
                    }
                }
                if isSearching {
                    Section(readable: "Search") {
                        if searchResults.isEmpty {
                            Text("No matching notes.")
                                .foregroundStyle(Color.readableSecondary)
                        } else {
                            ForEach(searchResults) { hit in
                                NavigationLink(value: hit.note) {
                                    SearchHitRow(hit: hit)
                                }
                            }
                        }
                    }
                }
                Section {
                    if let tag {
                        Button {
                            self.tag = nil
                        } label: {
                            Label("Tagged \(tag)", systemImage: "xmark.circle.fill")
                        }
                        .accessibilityIdentifier("clear-filter")
                    }
                    ForEach(shownNotes) { note in
                        NavigationLink(value: note) {
                            NoteRow(note: note)
                        }
                    }
                }
            }
            .accessibilityIdentifier("note-list")
            .searchable(text: $searchQuery, prompt: "Search notes")
            .accessibilityInputLabels(["Search notes"])
            .onChange(of: searchQuery) {
                runSearch()
            }
            .navigationTitle("Cairn")
            .navigationDestination(for: Note.self) { note in
                NoteDetailView(engine: engine, opened: note)
            }
            .navigationDestination(for: AskRoute.self) { _ in
                AskView(engine: engine, session: ask)
            }
            .navigationDestination(for: AdvancedRoute.self) { _ in
                AdvancedSettingsView(engine: engine)
            }
            .navigationDestination(for: BenchmarkRoute.self) { _ in
                BenchmarkView(engine: engine)
            }
            .navigationDestination(for: PrivacyRoute.self) { _ in
                PrivacyView()
            }
            .onChange(of: path.isEmpty) {
                if path.isEmpty {
                    ask.reset()
                }
            }
            .toolbar {
                ToolbarItem(placement: .topBarLeading) {
                    NavigationLink(value: AskRoute()) {
                        Label("Ask", systemImage: "bubble.left.and.text.bubble.right")
                    }
                    .accessibilityLabel("Ask about your notes")
                    .accessibilityIdentifier("ask-tab")
                }
                ToolbarItemGroup(placement: .topBarTrailing) {
                    NavigationLink(value: PrivacyRoute()) {
                        Label("Privacy", systemImage: "hand.raised")
                    }
                    .accessibilityLabel("Privacy, what runs on your device")
                    .accessibilityIdentifier("privacy-tab")
                    NavigationLink(value: AdvancedRoute()) {
                        Label("Advanced", systemImage: "gearshape")
                    }
                    .accessibilityIdentifier("advanced-settings")
                    NavigationLink(value: BenchmarkRoute()) {
                        Label("Benchmark", systemImage: "gauge.with.dots.needle.67percent")
                    }
                    .accessibilityIdentifier("benchmark-tab")
                    Button {
                        showScanner = true
                    } label: {
                        Label("Scan document", systemImage: "doc.viewfinder")
                    }
                    .accessibilityLabel("Scan document")
                    .accessibilityIdentifier("scan-button")
                    PhotosPicker(selection: $photo, matching: .images) {
                        Label("Add photo note", systemImage: "photo")
                    }
                    .accessibilityLabel("Add photo note")
                    .accessibilityIdentifier("photo-button")
                    if !engine.tags.isEmpty {
                        Menu("Filter notes by tag", systemImage: "line.3.horizontal.decrease.circle") {
                            Picker("Tag", selection: $tag) {
                                Text("All notes").tag(String?.none)
                                ForEach(engine.tags, id: \.self) { tag in
                                    Text(tag).tag(String?.some(tag))
                                }
                            }
                        }
                        .accessibilityLabel("Filter notes by tag")
                        .accessibilityIdentifier("tag-filter")
                    }
                }
            }
            .onChange(of: engine.tags) {
                if let tag, !engine.tags.contains(tag) {
                    self.tag = nil
                }
            }
            .onChange(of: photo) {
                guard let photo else { return }
                Task { await importPhoto(photo) }
            }
        }
        .sheet(isPresented: $isRecording) {
            RecordView(engine: engine) { tag = nil }
        }
        .sheet(isPresented: $showScanner) {
            DocumentScannerView(
                onScan: { url in
                    showScanner = false
                    captureImage(at: url)
                },
                onCancel: { showScanner = false }
            )
        }
        .fileImporter(isPresented: $isImporting, allowedContentTypes: [.audio]) { result in
            importAudio(result)
        }
        .task { await engine.monitorAvailability() }
        .onChange(of: scenePhase) {
            if scenePhase == .active {
                engine.refreshAvailability()
            }
        }
    }

    private func importAudio(_ result: Result<URL, any Error>) {
        do {
            let url = try result.get()
            let isScoped = url.startAccessingSecurityScopedResource()
            defer {
                if isScoped { url.stopAccessingSecurityScopedResource() }
            }
            try engine.capture(audio: url)
            captureError = nil
            tag = nil
        } catch {
            captureError = "Couldn't import that file: \(error.localizedDescription)"
        }
    }

    private func runSearch() {
        searchTask?.cancel()
        let query = searchQuery
        guard isSearching else {
            searchResults = []
            return
        }
        searchTask = Task {
            try? await Task.sleep(for: .milliseconds(200))
            guard !Task.isCancelled else { return }
            let hits = (try? await engine.search(query)) ?? []
            guard !Task.isCancelled else { return }
            searchResults = hits
        }
    }

    private func importPhoto(_ item: PhotosPickerItem) async {
        defer { photo = nil }
        do {
            guard let data = try await item.loadTransferable(type: Data.self) else { return }
            let url = FileManager.default.temporaryDirectory
                .appending(path: "pick-\(UUID().uuidString).jpg")
            try data.write(to: url)
            captureImage(at: url)
        } catch {
            captureError = "Couldn't import that photo: \(error.localizedDescription)"
        }
    }

    private func captureImage(at url: URL) {
        do {
            try engine.capture(image: url)
            captureError = nil
            tag = nil
        } catch {
            captureError = "Couldn't save that image: \(error.localizedDescription)"
        }
    }

    private func capture() {
        do {
            try engine.capture(text: draft)
            draft = ""
            captureError = nil
            tag = nil
        } catch CaptureError.emptyText {
            captureError = nil
        } catch {
            captureError = "Couldn't save this note: \(error.localizedDescription)"
        }
    }
}

private struct SearchHitRow: View {
    let hit: SearchResult

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(hit.note.title ?? String(hit.note.text.prefix(60)))
                .font(.headline)
            Text(hit.passage)
                .font(.subheadline)
                .lineLimit(3)
            if hit.isKeyword {
                Text("Keyword match")
                    .font(.caption2)
                    .foregroundStyle(Color.readableSecondary)
            }
        }
        .accessibilityElement(children: .combine)
        .accessibilityIdentifier("search-hit")
    }
}

private struct NoteRow: View {
    let note: Note

    @Environment(\.dynamicTypeSize) private var textSize

    var body: some View {
        // Side by side, the largest text would break the date and status mid-word.
        let footer = textSize.isAccessibilitySize
            ? AnyLayout(VStackLayout(alignment: .leading)) : AnyLayout(HStackLayout())
        VStack(alignment: .leading, spacing: 4) {
            if let title = note.title {
                Text(title)
                    .font(.headline)
            }
            if let status = note.transcription, note.text.isEmpty {
                TranscriptionStatusView(status: status)
            } else if let status = note.ocr, note.text.isEmpty {
                OCRStatusView(status: status)
            } else {
                Text(note.text)
                    .lineLimit(2)
            }
            if let summary = note.summary {
                Text(summary)
                    .font(.subheadline)
                    .foregroundStyle(Color.readableSecondary)
            }
            if !note.tags.isEmpty {
                Text(note.tags.map { "#\($0)" }.joined(separator: " "))
                    .font(.caption)
                    .foregroundStyle(.tint)
            }
            footer {
                if note.audioURL != nil {
                    Image(systemName: "waveform")
                        .font(.caption)
                        .foregroundStyle(Color.readableSecondary)
                        .accessibilityLabel("Voice note")
                }
                if note.imageURL != nil {
                    Image(systemName: "photo")
                        .font(.caption)
                        .foregroundStyle(Color.readableSecondary)
                        .accessibilityLabel("Photo note")
                }
                Text(note.createdAt, format: .dateTime.day().month().hour().minute())
                    .font(.caption)
                    .foregroundStyle(Color.readableSecondary)
                if !textSize.isAccessibilitySize { Spacer() }
                if !note.text.isEmpty {
                    EnrichmentStatusView(status: note.enrichment)
                }
            }
        }
        .accessibilityElement(children: .combine)
        .accessibilityIdentifier("note-row")
    }
}

#Preview {
    NoteListView(engine: try! CairnEngine(storage: .inMemory))
}
