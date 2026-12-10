# Contributing to ws2book

Thanks for your interest! Contributions, bug reports and ideas are welcome.
*(Podés abrir issues y PRs en español o inglés.)*

## Ground rules

- **Standalone, zero dependencies.** ws2book is a single Swift binary that uses only
  system frameworks (SQLite3, Vision, EventKit, SwiftUI, AppKit, CoreServices,
  Foundation). Please do **not** add SwiftPM packages or other external dependencies.
- **Privacy first.** The WhatsApp database is opened **read-only** — never write to it.
  Never log message contents. Never commit a real `whitelist.json` or any copy of the
  WhatsApp DB (both are git-ignored); they contain contact names and private messages.
- **The LLM prompt stays in Spanish (es-AR).** The extraction/summarization prompts are
  tuned for Río de la Plata Spanish because that's the language of the messages,
  regardless of the UI language.
- **UI is bilingual.** User-facing strings go through the `Loc.t("English", "Español")`
  helper in [`Sources/ws2book/Loc.swift`](Sources/ws2book/Loc.swift) so the app follows
  the system language. Add both languages for any new string.

## Project layout

Everything lives in `Sources/ws2book/`:

- `Paths`, `SQLite`, `SourceDB` — read-only access to WhatsApp's `ChatStorage.sqlite`.
- `Store` — ws2book's own SQLite DB (messages, events, cursors).
- `Heuristics` — stage 1: cheap candidate filter.
- `OCR` — Vision OCR for flyer images.
- `EventExtractor`, `LLMClient`, `OllamaClient`, `AnthropicClient`, `EventDate` — stage 2:
  LLM extraction and date sanity.
- `Service` — the ingest/extract pipeline and the watch loop.
- `CalendarService` — EventKit integration (with de-dup).
- `MCPServer` — JSON-RPC over stdio.
- `UIApp`, `UIViews`, `UIModels`, `Loc` — the SwiftUI macOS app.
- `main.swift` — CLI entry (`chats`, `scan`, `extract`, `run`, `mcp`, `ui`, `doctor`).

## Building & running

```bash
swift build                 # debug build → .build/debug/ws2book
./scripts/make-app.sh       # release build + ws2book.app bundle
ws2book doctor              # sanity-check media/OCR resolution
```

Develop against a local copy of the DB (no Full Disk Access needed) with the env
overrides documented in the [README](README.md#configuration-environment-variables),
e.g. `WS2BOOK_SOURCE`, `WS2BOOK_DATA`, `WS2BOOK_WHITELIST`.

## Pull requests

1. Open an issue first for anything non-trivial, so we can agree on the approach.
2. Keep PRs focused; one logical change per PR.
3. Make sure `swift build` is clean (no warnings) before pushing.
4. Match the existing style: Spanish code comments, small focused types, no new deps.
5. Describe what you changed and how you tested it.

## Reporting bugs

Include your macOS version, whether you granted Full Disk Access, and the output of
`ws2book doctor` (it never prints message contents). Never paste private chat data.
