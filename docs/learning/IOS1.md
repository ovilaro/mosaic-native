# IOS1 — models and payload

**Concepts covered.** Codable against a real API surface: `description`/`first_sentence` arrive as
a string or `{ type, value }`, `contributions` as strings or `{ name }`, and search arrays can be
absent, so the types decode all of it without a force-unwrap. Unknown upstream fields cannot
survive a typed model, so the envelope keeps `game`/`book` as a `JSONValue` tree and only `display`
is rewritten; the round-trip test proves a fake `futureField` survives. `display` is derived once
at write time (§1.1) and stored, so views never walk JSON. Identity is `UUIDv5` over
`"<category>:<apiId>"` (SHA-1, version/variant bits set), tested against the four frozen vectors.
Fixtures are read from `shared/fixtures` by walking up from `#filePath` — no copies, so iOS and
Android always execute the same bytes.

**Exercise.** Add a new field to a payload in `shared/fixtures/merge/case-01-add-both-sides.json`
(for example `game.esrb`), re-run `swift test`, and prove it survives `ItemPayload` encode/decode.
Then change one `storyInfo` label rule in `DisplayDerivation` and watch the golden-payload test
fail — that is the contract doing its job.
