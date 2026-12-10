# IOS6 — search feature

**Concepts covered.** A search box is a small scheduler, not a text field: every keystroke assigns
`SearchViewModel.query`, which cancels the previous task and starts a cancellable 400 ms sleep
before touching the network. The view model owns a generation counter and only the current
generation may publish, so even a late response that survives cancellation cannot overwrite a
newer query — the service's own `isLatest` guard is the second line of defence. Scopes (All /
Games / Books) are mapped to a `SearchSources` option set, persisted as the search-range filter
booleans, and a scope change re-queries only the selected source, so a books-only search costs no
IGDB request. Results arrive interleaved by the actor service; paging asks for page N + 1 and merges
with a `Set<UUID>` keyed on the deterministic `SearchResult.id`, which is why a row repeated on two
pages appears once. The added state is never stored on a result: each page runs exactly one
`addedApiIds()` query and the row derives its plus/trash control from that set. The screen itself is
`.searchable` + `.searchScopes` + `.searchSuggestions` over a lazy `List`, with per-source failure
banners and a retry, a real `ContentUnavailableView.search` empty state, a confirmation dialog for
removal, `.success`/`.warning` haptics, and recent searches persisted through `SettingsStore`. UI
tests use a debug-only `UITestSearchService`, which proves add/remove end to end without the real
APIs.

**Exercise.** Put the phone in airplane mode and type a query, then type a different one before the
first failure banner appears: confirm that only the second term is recorded as recent, that the
banner names the failed source, and that Retry after re-enabling the network fills the list without
duplicating anything already shown.
