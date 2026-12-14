import SwiftUI

/// Like the rest of Settings, edits here take effect when the user saves.
struct VocabularyReview: View {
    typealias Entry = VocabularyLibrary.Entry
    let library: VocabularyLibrary
    @Binding var edits: [VocabularyLibrary.Edit]
    let enabled: Bool

    @Environment(\.dismiss) private var dismiss
    @State private var tab: Entry.Status = .suggested
    @State private var search = ""
    @State private var editing: Entry?
    @State private var spelling = ""
    @State private var confirmingClear = false

    var body: some View {
        let words = library.applying(edits)
        let matches = words.ranked.filter {
            $0.status == tab && (search.isEmpty || $0.word.localizedCaseInsensitiveContains(search))
        }
        VStack(alignment: .leading, spacing: 14) {
            Text("Vocabulary").font(.title2.bold())
            Picker("Words", selection: $tab) {
                Text("Suggested").tag(Entry.Status.suggested)
                Text("Learned").tag(Entry.Status.learned)
                Text("Ignored").tag(Entry.Status.ignored)
            }
            .pickerStyle(.segmented)
            .labelsHidden()
            .onChange(of: tab) { search = "" }

            Text(explanation)
                .foregroundStyle(.secondary)
                .font(.callout)
                .fixedSize(horizontal: false, vertical: true)
            TextField("Search words", text: $search)
                .textFieldStyle(.roundedBorder)
            ScrollView {
                LazyVStack(spacing: 0) {
                    ForEach(matches) { entry in
                        row(entry)
                        Divider()
                    }
                }
                .padding(.horizontal, 12)
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .background(Theme.segmentTrack, in: RoundedRectangle(cornerRadius: 8))
            .overlay {
                if matches.isEmpty {
                    Text(emptyMessage).foregroundStyle(.secondary)
                        .multilineTextAlignment(.center).padding()
                }
            }

            HStack {
                Button("Clear vocabulary…", role: .destructive) { confirmingClear = true }
                    .disabled(words.entries.isEmpty)
                    .confirmationDialog("Clear all suggestions, learned words and exclusions?", isPresented: $confirmingClear) {
                        Button("Clear vocabulary", role: .destructive) { edits.append(.clear) }
                    } message: {
                        Text("Your personal dictionary will be kept. Ignored words can appear again.")
                    }
                Spacer()
                Text("Save in Settings to apply changes.").font(.caption).foregroundStyle(.secondary)
                Button("Done") { dismiss() }
                    .keyboardShortcut(.defaultAction)
            }
        }
        .padding(20)
        .frame(width: 520, height: 455)
        .alert("Edit spelling", isPresented: Binding(
            get: { editing != nil }, set: { if !$0 { editing = nil } }
        ), presenting: editing) { entry in
            TextField("Spelling", text: $spelling)
            Button("Update") { edits.append(.rename(entry.id, spelling)) }
                .disabled(!words.canRename(entry.id, to: spelling))
            Button("Cancel", role: .cancel) {}
        } message: { entry in
            Text(entry.status == .learned
                 ? "This replaces the approved spelling sent to Gemini when learning is on."
                 : "You can approve this spelling after editing.")
        }
    }

    private var explanation: String {
        switch tab {
        case .suggested:
            return "Repeated words and matches in text boxes or windows rank higher. Approve a spelling to include it in future Gemini dictations when learning is on."
        case .learned:
            return enabled
                ? "Gemini receives these approved spellings alongside your personal dictionary. Delete a word to stop including it, or ignore it to prevent future suggestions."
                : "Learning is off. These approved spellings stay on this Mac until you enable learning again."
        case .ignored:
            return "VoiceBar skips these words when learning and gathering automatic context. Your personal dictionary still takes priority."
        }
    }

    private var emptyMessage: String {
        if !search.isEmpty { return "No matching words" }
        switch tab {
        case .suggested: return enabled ? "New suggestions appear here after you dictate." : "Turn on learning and save Settings to collect suggestions."
        case .learned: return "Words you approve appear here."
        case .ignored: return "No ignored words"
        }
    }

    private func row(_ entry: Entry) -> some View {
        HStack(spacing: 10) {
            VStack(alignment: .leading, spacing: 2) {
                Text(verbatim: entry.word).fontWeight(.medium).lineLimit(2)
                if tab != .ignored {
                    Text("Spoken \(entry.spoken)  ·  In context \(entry.inContext)")
                        .font(.caption).foregroundStyle(.secondary)
                }
            }
            Spacer(minLength: 6)
            if tab == .ignored {
                Button("Unignore") { edits.append(.delete(entry.id)) }
            } else {
                if tab == .suggested {
                    Button("Approve") { edits.append(.approve(entry.id)) }
                        .accessibilityLabel("Approve \(entry.word) for Gemini")
                }
                Menu {
                    Button("Edit spelling…") {
                        spelling = entry.word
                        editing = entry
                    }
                    Button("Ignore") { edits.append(.ignore(entry.id)) }
                    Button("Delete", role: .destructive) { edits.append(.delete(entry.id)) }
                } label: {
                    Image(systemName: "ellipsis.circle")
                }
                .menuStyle(.borderlessButton)
                .menuIndicator(.hidden)
                .fixedSize()
                .accessibilityLabel("More actions for \(entry.word)")
            }
        }
        .padding(.vertical, 9)
    }
}
