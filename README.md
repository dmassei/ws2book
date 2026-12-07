# WhatsappDM

Lector **solo lectura** de WhatsApp Desktop (Mac). Detecta mensajes nuevos de forma
incremental, filtra lo importante (eventos/citas) y lo copia a una base propia.
Nunca envía ni modifica nada en WhatsApp. Ver [SPEC.md](SPEC.md) para el diseño completo.

## Requisitos
- Swift 6.1+ (ya incluido con las Command Line Tools de Xcode).
- macOS 13+.

## Build
```
swift build
```
El binario queda en `.build/debug/whatsappdm` (o `.build/release/` con `swift build -c release`).

## Uso
```
whatsappdm chats [--min N]   # lista chats para armar la lista blanca
whatsappdm scan              # procesa un lote incremental y termina
whatsappdm run               # modo servicio (sondeo continuo)
```

### Lista blanca
Solo se procesan los chats configurados. Copiá el ejemplo y editalo:
```
cp config/whitelist.example.json whitelist.json
whatsappdm chats            # mirá los PK / nombres y completá whitelist.json
```
`whitelist.json` está en `.gitignore` (contiene nombres de contactos).

### Desarrollo contra la copia local
La copia de prueba `ChatStorage.sqlite` vive en esta carpeta (gitignored). Para usarla:
```
WHATSAPPDM_SOURCE="$PWD/ChatStorage.sqlite" \
WHATSAPPDM_DATA="$PWD/dev.sqlite" \
WHATSAPPDM_WHITELIST="$PWD/whitelist.json" \
./.build/debug/whatsappdm scan
```

## Estado
- [x] Lector solo-lectura del origen (SQLite3 del sistema, sin deps).
- [x] Base propia normalizada + cursor incremental idempotente (por stanza_id).
- [x] Heurística de candidatos (etapa 1).
- [x] OCR de imágenes con Vision (on-demand).
- [x] Lista blanca por config.
- [ ] Extractor de eventos con LLM (etapa 2) — hoy es stub.
- [ ] FSEvents sobre el -wal (hoy solo sondeo).
- [ ] Servidor MCP (fase 2).
- [ ] launchd para correr como servicio de usuario.
