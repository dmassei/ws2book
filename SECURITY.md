# Security Policy

*(Podés reportar en español o inglés.)*

## Supported versions

Only the latest release is supported. Please test against `main` or the most recent
tagged release before reporting.

| Version | Supported |
|---------|-----------|
| 0.1.x   | ✅        |
| < 0.1   | ❌        |

## Reporting a vulnerability

**Please do not open a public issue for security problems.**

Report privately through GitHub: go to the repository's **Security** tab →
**Report a vulnerability** (GitHub private vulnerability reporting / security advisories).
If that is unavailable to you, open a minimal public issue that says only *"security report,
please enable private reporting"* — without any details or private data — and the maintainer
will follow up.

Please include:
- affected version (release tag or commit),
- macOS version,
- steps to reproduce and the impact,
- **no** real chat data, contact names, or message contents.

You can expect an initial acknowledgment within about a week. Fixes for confirmed issues
land in the next release, and credit is given unless you prefer to stay anonymous.

## Scope & design notes

ws2book is a local macOS tool with a privacy-first design:

- It opens the WhatsApp database **read-only** and never writes to it.
- Message analysis runs on a **local** model (Ollama); nothing is uploaded unless you
  explicitly opt into the optional Anthropic provider (`WS2BOOK_PROVIDER=anthropic`).
- The only network calls are to your local Ollama endpoint (default `localhost:11434`),
  or to the Anthropic API if you enabled that provider.
- Real `whitelist.json` files and any copy of the WhatsApp database are git-ignored and
  must never be committed; they contain private data.

Things especially worth reporting: any path where message contents could be written to
logs or sent over the network unintentionally, any write to the WhatsApp source database,
or any way the MCP server could expose data beyond the local user's own event DB.
