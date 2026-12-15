import CairnCore
import SwiftUI
import UniformTypeIdentifiers

/// The Ask screen on the navigation stack, which also holds notes.
private struct AskRoute: Hashable {}

struct NoteListView: View {
    let engine: CairnEngine

    @Environment(\.scenePhase) private var scenePhase
    @State private var draft = ""
    @State private var captureError: String?
    @State private var isRecording = false
    @State private var isImporting = false
    /// The tag the list is filtered by, if any.
    @State private var tag: String?
    @State private var path = NavigationPath()
    @State private var ask = AskSession()
    @State private var searchQuery = ""
    @State private var searchResults: [SearchResult] = []
    @State private var searchTask: Task<Void, Never>?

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
                        .accessibilityIdentifier("capture-field")
                    Button("Record a voice note", systemImage: "mic") {
                        isRecording = true
                    }
                    .accessibilityIdentifier("record-button")
                    Button("Import audio", systemImage: "square.and.arrow.down") {
                        isImporting = true
                    }
                    .accessibilityIdentifier("import-button")
                    if let captureError {
                        Text(captureError)
                            .font(.footnote)
                            .foregroundStyle(.red)
                    }
                }
                if let notice = engine.availability.notice {
                    Section {
                        AvailabilityNoticeView(notice: notice)
                    }
                }
                if isSearching {
                    Section("Search") {
                        if searchResults.isEmpty {
                            Text("No matching notes.")
                                .foregroundStyle(.secondary)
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
            // Back on the list means Ask is closed.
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
                    .accessibilityIdentifier("ask-tab")
                }
                if !engine.tags.isEmpty {
                    ToolbarItem(placement: .topBarTrailing) {
                        Menu("Filter by tag", systemImage: "line.3.horizontal.decrease.circle") {
                            Picker("Tag", selection: $tag) {
                                Text("All notes").tag(String?.none)
                                ForEach(engine.tags, id: \.self) { tag in
                                    Text(tag).tag(String?.some(tag))
                                }
                            }
                        }
                        .accessibilityIdentifier("tag-filter")
                    }
                }
            }
            // A tag that no note carries any more can't stay selected.
            .onChange(of: engine.tags) {
                if let tag, !engine.tags.contains(tag) {
                    self.tag = nil
                }
            }
        }
        .sheet(isPresented: $isRecording) {
            // The new note has no tags yet; a filter would hide it.
            RecordView(engine: engine) { tag = nil }
        }
        .fileImporter(isPresented: $isImporting, allowedContentTypes: [.audio]) { result in
            importAudio(result)
        }
        // On the stack, so it keeps running while a note is open.
        .task { await engine.monitorAvailability() }
        .onChange(of: scenePhase) {
            // Coming back from Settings shouldn't wait for the next poll.
            if scenePhase == .active {
                engine.refreshAvailability()
            }
        }
    }

    private func importAudio(_ result: Result<URL, any Error>) {
        do {
            let url = try result.get()
            // Files outside the app's container can only be read inside this scope.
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

    private func capture() {
        do {
            try engine.capture(text: draft)
            draft = ""
            captureError = nil
            // The new note has no tags yet; a filter would hide it.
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
                    .foregroundStyle(.secondary)
            }
        }
        .accessibilityIdentifier("search-hit")
    }
}

private struct NoteRow: View {
    let note: Note

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            if let title = note.title {
                Text(title)
                    .font(.headline)
            }
            if let status = note.transcription, note.text.isEmpty {
                TranscriptionStatusView(status: status)
            } else {
                Text(note.text)
                    .lineLimit(2)
            }
            if let summary = note.summary {
                Text(summary)
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
            }
            if !note.tags.isEmpty {
                Text(note.tags.map { "#\($0)" }.joined(separator: " "))
                    .font(.caption)
                    .foregroundStyle(.tint)
            }
            HStack {
                if note.audioURL != nil {
                    Image(systemName: "waveform")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .accessibilityLabel("Voice note")
                }
                Text(note.createdAt, format: .dateTime.day().month().hour().minute())
                    .font(.caption)
                    .foregroundStyle(.secondary)
                Spacer()
                // A note without words has nothing to enrich.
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
