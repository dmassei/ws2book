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
whatsappdm chats [--min N]      # lista chats para armar la lista blanca
whatsappdm scan                 # procesa un lote incremental y termina
whatsappdm extract [--limit N]  # corre el extractor LLM sobre candidatos pendientes
whatsappdm run                  # modo servicio: ingesta continua (FSEvents + sondeo)
```

### Extracción de eventos (etapa 2, LLM)
`scan` guarda los candidatos (heurística). `extract` les pasa un LLM para sacar el
evento estructurado (título, fecha/hora, lugar) a la tabla `events`.

Por defecto usa **Ollama local** (gratis y privado: los mensajes no salen de la Mac).
Requiere `ollama serve` corriendo y el modelo descargado.
```
# default: provider=ollama, model=qwen2.5:7b
./.build/debug/whatsappdm extract --limit 20

# más rápido para backfill masivo (menos preciso):
WHATSAPPDM_MODEL=qwen2.5:3b-instruct ./.build/debug/whatsappdm extract --limit 200
```
Velocidad orientativa: ~11 s/mensaje con qwen2.5:7b; el 3b es varias veces más rápido.

Alternativa en la nube (Claude):
```
WHATSAPPDM_PROVIDER=anthropic ANTHROPIC_API_KEY=... WHATSAPPDM_MODEL=claude-haiku-5-5 \
  ./.build/debug/whatsappdm extract --limit 20
```
`WHATSAPPDM_MIN_CONFIDENCE` (default 0.6) descarta eventos dudosos.

### Servidor MCP (fase 2)
`whatsappdm mcp` expone la base propia como servidor MCP (JSON-RPC 2.0 sobre stdio),
en Swift puro sin dependencias — sigue siendo el mismo binario único. Solo lee la base
propia, nunca el origen de WhatsApp. Tools: `buscar_mensajes`, `listar_eventos`, `estado`.

Para registrarlo en un cliente MCP (config JSON tipo gestor-dm):
```json
{
  "command": "/ruta/al/whatsappdm",
  "args": ["mcp"],
  "env": { "WHATSAPPDM_DATA": "/ruta/a/whatsappdm.sqlite" }
}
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

### Servicio continuo (launchd)
`whatsappdm run` reacciona a los cambios del `-wal` vía FSEvents (con sondeo de respaldo
cada 45 s) e **ingesta** los mensajes nuevos de la lista blanca. La extracción de eventos
(`extract`) es un paso aparte (se puede correr a mano o agendar).

Para que corra solo con tu sesión (LaunchAgent):
```bash
swift build -c release
sudo cp .build/release/whatsappdm /usr/local/bin/whatsappdm
```
Editá `launchd/com.dmassei.whatsappdm.plist` reemplazando los marcadores `{{...}}` y:
```bash
cp launchd/com.dmassei.whatsappdm.plist ~/Library/LaunchAgents/
launchctl load ~/Library/LaunchAgents/com.dmassei.whatsappdm.plist
# ver logs:  tail -f ~/Library/Logs/whatsappdm.log
```
**Permiso de macOS**: dale *Acceso total al disco* (System Settings → Privacy & Security →
Full Disk Access) al binario `/usr/local/bin/whatsappdm`, para que pueda leer el Group
Container de WhatsApp. El permiso va solo a este binario, no al agente que consulta el MCP.

## Estado
- [x] Lector solo-lectura del origen (SQLite3 del sistema, sin deps).
- [x] Base propia normalizada + cursor incremental idempotente (por stanza_id).
- [x] Heurística de candidatos (etapa 1).
- [x] OCR de imágenes con Vision (on-demand).
- [x] Lista blanca por config.
- [x] Extractor de eventos con LLM (etapa 2) — Ollama local (default) o Claude; probado en vivo contra Ollama.
- [x] Servidor MCP (fase 2) — JSON-RPC stdio, sin deps; probado en vivo.
- [x] FSEvents sobre el -wal + sondeo de respaldo (servicio `run`).
- [x] launchd para correr como servicio de usuario (plantilla + instrucciones).
