# IOS3 — networking

**Concepts covered.** Swift concurrency on a real request path: `async let` starts IGDB and Open
Library before either is awaited (parity.md row 6), `Task.checkCancellation()` plus a generation
counter make the newer query win when two stub responses finish out of order (row 3), and every
failure becomes an `APIError` instead of a dropped request or a crash. The `RateLimiter` actor
reserves the next slot **before** it suspends — that ordering is what keeps reentrant callers from
firing together — and an injected `RateLimitClock` proves the waits without sleeping: IGDB 250 ms,
Open Library 400 ms with a `User-Agent` on every call (rows 1 and 21). The IGDB token provider is a
second actor: one in-flight fetch is shared by concurrent searches, the token is valid until
`issued + expires_in − 300`, and a 401 invalidates it and retries exactly once (row 22). APICalypse
escaping is isolated in `IGDBQuery` so `"`, `\` and CR/LF are testable without a network (row 2).
Decoding distinguishes "no results" from "nothing usable": an empty page stays `ok(0)`, while a
non-empty page whose entries all fail to decode is a source failure, so the UI offers a retry
instead of an empty state.
Tests use a `URLProtocol` stub for the clients and injected `GameSearching`/`BookSearching` sources
for the fan-out, so the fast lane stays in the low seconds.

**Exercise.** Reproduce the Flutter defect in a scratch copy: make `RateLimiter.acquire()` return
immediately when the slot is in the future, run five back-to-back searches, and watch four of them
return `[]`. Then restore the actor's reserved slot and prove that all five requests complete, with
the recording clock showing four waits of the configured interval — the test parity row 1 requires.
