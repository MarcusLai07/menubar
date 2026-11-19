//
//  EncoreSearchModel.swift
//  Project: Menubar
//
//  Copyright © 2026 Marcus Lai
//  Licensed under the GNU GPLv3

import Foundation
import Observation

/// Search: suggestions while typing, results in YouTube's order, filter chips.
@MainActor
@Observable
final class EncoreSearchModel {
    private let client: InnerTubeClient

    var text = ""
    private(set) var suggestions: [Suggestion] = []
    private(set) var query = ""
    private(set) var params: String?
    private(set) var results: SearchPage?
    private(set) var isLoading = false
    private(set) var isLoadingMore = false
    private(set) var error: String?

    @ObservationIgnored private var suggestTask: Task<Void, Never>?
    @ObservationIgnored private var searchTask: Task<Void, Never>?

    init(client: InnerTubeClient) {
        self.client = client
    }

    /// Called as the field changes; asks for suggestions after a short pause.
    func textChanged() {
        suggestTask?.cancel()
        let input = text.trimmingCharacters(in: .whitespaces)
        // Empty, or just filled in with the query that was searched: nothing to suggest.
        guard !input.isEmpty, input != query else {
            suggestions = []
            return
        }
        suggestTask = Task {
            try? await Task.sleep(for: .milliseconds(180))
            guard !Task.isCancelled else { return }
            let found = (try? await client.suggestions(input)) ?? []
            guard !Task.isCancelled, text.trimmingCharacters(in: .whitespaces) == input else { return }
            suggestions = found
        }
    }

    func clearSuggestions() {
        suggestTask?.cancel()
        suggestions = []
    }

    func submit(_ query: String, params: String? = nil) {
        clearSuggestions()
        text = query
        self.query = query
        self.params = params
        searchTask?.cancel()
        searchTask = Task { await run() }
    }

    /// A filter chip (Songs, Albums…); choosing the selected one again shows everything.
    func select(_ chip: Chip) {
        let endpoint = chip.isSelected ? chip.deselect : chip.endpoint
        params = chip.isSelected ? nil : (endpoint?.params ?? chip.endpoint?.params)
        searchTask?.cancel()
        searchTask = Task { await run() }
    }

    private func run() async {
        isLoading = true
        error = nil
        defer { isLoading = false }
        do {
            let page = try await client.search(query, params: params)
            guard !Task.isCancelled else { return }
            results = page
        } catch {
            guard !Task.isCancelled else { return }
            self.error = error.localizedDescription
        }
    }

    func loadMore() async {
        guard let token = results?.continuation, !isLoadingMore else { return }
        isLoadingMore = true
        defer { isLoadingMore = false }
        results?.continuation = nil
        let forQuery = query
        guard let more = try? await client.search(continuation: token), forQuery == query, var current = results else {
            results?.continuation = token
            return
        }
        let added = more.shelves.flatMap(\.items)
        if let index = current.shelves.lastIndex(where: { $0.style == .list }) {
            let start = current.shelves[index].items.count
            current.shelves[index].items += added.enumerated().map { $1.renumbered(start + $0) }
        } else {
            current.shelves.append(Shelf(id: "more", title: nil, style: .list, items: added))
        }
        current.continuation = more.continuation
        results = current
    }
}
