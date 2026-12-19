import Dependencies
import EhCore
import EhDatabase
import EhModels
import Foundation
import Observation

/// Quick Search sheet managing saved keywords: add, edit, delete and reorder.
@Observable
public final class QuickSearchModel {
    public private(set) var words: [QuickSearchWord] = []
    public private(set) var isLoading = true
    public var isEditing = false

    public var editor: QuickSearchEditor?
    public var draft = QuickSearchWord.empty
    public var pendingDeletion: QuickSearchWord?

    @ObservationIgnored @Dependency(\.database) private var database

    public init() {}

    public func observe() async {
        do {
            for try await words in database.observeQuickSearchWords() {
                self.words = words
                isLoading = false
            }
        } catch {
            isLoading = false
        }
    }

    public func toggleEditing() { isEditing.toggle() }

    public func startAdding() {
        draft = .empty
        editor = .newWord
    }

    public func startEditing(_ word: QuickSearchWord) {
        draft = word
        editor = .editWord(word.id)
    }

    public var canSaveDraft: Bool {
        !draft.content.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
    }

    public func saveDraft() async {
        guard canSaveDraft, let editor else { return }
        let word = QuickSearchWord(
            id: draft.id,
            name: draft.name.trimmingCharacters(in: .whitespacesAndNewlines),
            content: draft.content.trimmingCharacters(in: .whitespacesAndNewlines)
        )
        switch editor {
        case .newWord:
            words.append(word)
            try? await database.insertQuickSearchWord(word)
        case .editWord:
            if let index = words.firstIndex(where: { $0.id == word.id }) {
                words[index] = word
            }
            try? await database.updateQuickSearchWord(word)
        }
        self.editor = nil
    }

    public func requestDeletion(of word: QuickSearchWord) {
        pendingDeletion = word
    }

    public func confirmDeletion() async {
        guard let word = pendingDeletion else { return }
        pendingDeletion = nil
        await delete(ids: [word.id])
    }

    public func delete(atOffsets offsets: IndexSet) async {
        await delete(ids: offsets.compactMap { words.indices.contains($0) ? words[$0].id : nil })
    }

    public func move(fromOffsets source: IndexSet, toOffset destination: Int) async {
        words = Self.moving(words, fromOffsets: source, toOffset: destination)
        try? await database.reorderQuickSearchWords(words.map(\.id))
    }

    nonisolated static func moving<Element>(
        _ elements: [Element], fromOffsets source: IndexSet, toOffset destination: Int
    ) -> [Element] {
        let moved = source.filter(elements.indices.contains).map { elements[$0] }
        var result = elements.enumerated().filter { !source.contains($0.offset) }.map(\.element)
        let insertion = destination - source.count(in: 0..<min(destination, elements.count))
        result.insert(contentsOf: moved, at: max(0, min(insertion, result.count)))
        return result
    }

    private func delete(ids: [UUID]) async {
        words.removeAll { ids.contains($0.id) }
        for id in ids {
            try? await database.deleteQuickSearchWord(id: id)
        }
    }
}

nonisolated public enum QuickSearchEditor: Hashable, Identifiable, Sendable {
    case newWord
    case editWord(UUID)

    public var id: Self { self }
}
