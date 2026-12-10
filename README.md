# ws2book

*Read in [Español](README.es.md).*

**ws2book** turns your WhatsApp Desktop chats into calendar events, locally and
privately. It reads your WhatsApp database **read-only**, finds messages (and flyer
images) that look like events, extracts the structured event with a **local LLM**, and
lets you add it to Apple Calendar — from a small native macOS app.

Nothing ever leaves your Mac: messages are analyzed by a local model (Ollama) and only
the events you choose are written to your calendar. ws2book never sends, replies to, or
modifies anything in WhatsApp.

![The ws2book macOS app](docs/screenshot-en.png)

*The native macOS app (sample data). The UI is bilingual — English or Spanish, following your Mac's language.*

> **Unofficial / independent project.** ws2book is not affiliated with, endorsed by, or
> connected to WhatsApp or Meta. "WhatsApp" is a trademark of its respective owner; here
> "ws" is used only as a generic shorthand. ws2book only *reads* the local database that
> WhatsApp Desktop already stores on your machine; it does not connect to WhatsApp's
> servers or automate the app. It may break if WhatsApp changes its local schema.

## Why

Event invites arrive constantly in WhatsApp groups — as text or as flyer images — and
they rarely make it to your calendar. Cloud tools would mean uploading private chats.
ws2book keeps everything local: a single self-contained Swift binary (no external
dependencies), a local model for the "intelligence", and your explicit approval before
anything reaches your calendar.

## How it works

```
WhatsApp Desktop DB  ──read-only──►  heuristics  ──►  local LLM  ──►  events  ──►  Apple Calendar
(ChatStorage.sqlite)                 (cheap filter)   (Ollama)       (your DB)      (your approval)
        │                                                               ▲
        └─ flyer images ──► Vision OCR ─────────────────────────────────┘
```

1. **Read-only ingest.** Incrementally reads new messages from the chats you whitelisted
   (per-chat cursor, idempotent by message id). Never writes to WhatsApp's database.
2. **Heuristics (stage 1).** A cheap filter keeps only messages with a temporal/scheduling
   signal, so the model isn't called on noise.
3. **Flyer OCR.** Event images are run through Apple's Vision OCR and fed into the pipeline.
4. **LLM extraction (stage 2).** A local model (Ollama, default `qwen2.5:3b-instruct`)
   turns each candidate into a structured event (title, start/end, location), resolving
   relative dates against the message date.
5. **Review & schedule.** The desktop app shows the events, the flyer, the message text,
   an AI summary of the surrounding conversation, and a one-click "Add to Calendar"
   (with per-message de-duplication so the same event never lands twice).

## Features

- 🔒 **Local & private** — messages never leave your Mac; only chosen events hit the calendar.
- 📦 **Standalone** — one Swift binary, zero external dependencies (system frameworks only).
- 🧠 **Heuristics + local LLM** — cheap filter first, then a local model for accuracy.
- 🖼️ **Flyer OCR** — reads dates/places from event images (Apple Vision).
- 🖥️ **Native macOS app** — whitelist, event list, flyer/context pane, AI summary, scheduling.
- 🧩 **De-duplication** — the same event forwarded across groups is collapsed to one row.
- 📆 **Apple Calendar** — add events with a stable marker so re-runs don't duplicate them.
- 🔌 **MCP server** — exposes your own event DB to an agent (JSON-RPC over stdio, no SDK).

## Requirements

- macOS 13+.
- Swift 6.1+ (ships with the Xcode Command Line Tools).
- [Ollama](https://ollama.com) running locally with a model pulled, e.g.:
  ```bash
  ollama pull qwen2.5:3b-instruct
  ```
- **Full Disk Access** for the binary/app (to read WhatsApp's Group Container).
- **Calendar access** (requested on first scheduling; the app is bundled so the grant sticks).

## Build

```bash
swift build -c release
```

The binary lands in `.build/release/ws2book`. To build the **desktop app** bundle (needed
for the Calendar permission to persist and to launch the GUI):

```bash
./scripts/make-app.sh
```

This produces `ws2book.app`. Move it to `/Applications`, then grant it Full Disk Access in
**System Settings → Privacy & Security → Full Disk Access** before the first run.

## The desktop app

Launch `ws2book.app` (or `ws2book ui`). Single window, three panes:

- **Whitelist (left)** — only the chats you selected are shown (privacy). "Edit" opens a
  dialog with every chat ordered by activity, to tick which ones to analyze.
- **Events (center)** — upcoming events. Toggles for "Hide scheduled" and "Past".
  The refresh button scans, extracts, and reloads in one go.
- **Flyer / detail (right)** — the flyer image (phone-sized), OCR / message text, and the
  surrounding conversation with an on-demand **AI summary** to judge if it's real or noise.

## CLI

The same binary is also a CLI:

```bash
ws2book chats [--min N]      # list chats to build the whitelist
ws2book scan                 # one incremental ingest pass, then exit
ws2book extract [--limit N]  # run the LLM extractor over pending candidates
ws2book run                  # service mode: continuous ingest (FSEvents + polling)
ws2book mcp                  # MCP server over stdio
ws2book ui                   # launch the desktop app
ws2book doctor               # diagnose media/OCR resolution
ws2book version
```

### Whitelist

Only whitelisted chats are processed. Copy the example and edit it (the app can also manage
it from the UI):

```bash
cp config/whitelist.example.json whitelist.json
ws2book chats   # see the PKs / names and fill whitelist.json
```

`whitelist.json` is git-ignored (it contains contact names).

### MCP server

`ws2book mcp` exposes your own event DB as an MCP server (JSON-RPC 2.0 over stdio), in pure
Swift with no dependencies — still the same single binary. It only reads your own DB, never
WhatsApp's source. Tools: `buscar_mensajes`, `listar_eventos`, `estado`.

```json
{
  "command": "/path/to/ws2book",
  "args": ["mcp"],
  "env": { "WS2BOOK_DATA": "/path/to/ws2book.sqlite" }
}
```

### Service (launchd)

`ws2book run` reacts to WhatsApp's `-wal` changes via FSEvents (with a backup poll) and
ingests new whitelisted messages. Extraction (`extract`) is a separate step you can run or
schedule. See `launchd/com.dmassei.ws2book.plist` for a LaunchAgent template — fill the
`{{...}}` markers, copy it to `~/Library/LaunchAgents/`, and `launchctl load` it. Grant
Full Disk Access to the installed binary.

## Configuration (environment variables)

| Variable | Default | Purpose |
|---|---|---|
| `WS2BOOK_SOURCE` | WhatsApp Group Container | Path to the source `ChatStorage.sqlite` (dev override). |
| `WS2BOOK_DATA` | `~/Library/Application Support/ws2book/ws2book.sqlite` | ws2book's own DB. |
| `WS2BOOK_WHITELIST` | `./whitelist.json` or `~/.config/ws2book/whitelist.json` | Whitelist file. |
| `WS2BOOK_PROVIDER` | `ollama` | LLM provider: `ollama` (local) or `anthropic`. |
| `WS2BOOK_MODEL` | `qwen2.5:3b-instruct` | Model name. Try `qwen2.5:7b` for more accuracy. |
| `WS2BOOK_OLLAMA_URL` | `http://localhost:11434` | Ollama endpoint. |
| `ANTHROPIC_API_KEY` | — | Required when `WS2BOOK_PROVIDER=anthropic`. |
| `WS2BOOK_MIN_CONFIDENCE` | `0.6` | Drop events below this confidence. |
| `WS2BOOK_SCAN_DAYS` | `45` | How many days back each scan window covers. |
| `WS2BOOK_PAST_DAYS` | `7` | How far back the "Past" toggle shows events. |
| `WS2BOOK_CONTEXT_GAP_MIN` | `180` | Minutes of silence that mark a topic boundary for the context window. |

### Running against a local copy (development)

```bash
WS2BOOK_SOURCE="$PWD/ChatStorage.sqlite" \
WS2BOOK_DATA="$PWD/dev.sqlite" \
WS2BOOK_WHITELIST="$PWD/whitelist.json" \
./.build/debug/ws2book scan
```

## Privacy

- WhatsApp's database is opened **read-only**; ws2book never writes to or checkpoints it.
- Message contents are analyzed by a **local** model; nothing is uploaded (unless you
  explicitly opt into the Anthropic provider).
- Only the events **you** approve are written to Apple Calendar.
- Your real `whitelist.json` and any copy of the WhatsApp DB are git-ignored and must never
  be committed — they contain contact names and private messages.

## License

[MIT](LICENSE) © Daniel Massei.
