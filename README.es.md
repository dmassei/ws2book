# ws2book

*Read in [English](README.md).*

**ws2book** convierte tus chats de WhatsApp Desktop en eventos de calendario, de forma
local y privada. Lee la base de WhatsApp **solo lectura**, detecta mensajes (y flyers de
imagen) que parecen eventos, extrae el evento estructurado con un **LLM local** y te deja
agregarlo al Calendario de Apple — desde una pequeña app nativa de macOS.

Nada sale de tu Mac: los mensajes los analiza un modelo local (Ollama) y solo los eventos
que elegís se escriben en el calendario. ws2book nunca envía, responde ni modifica nada en
WhatsApp.

![La app de escritorio de ws2book](docs/screenshot.png)

*La app nativa de macOS (datos de ejemplo). La interfaz es bilingüe — inglés o español, según el idioma de tu Mac.*

> **Proyecto no oficial / independiente.** ws2book no está afiliado, avalado ni conectado
> con WhatsApp ni Meta. "WhatsApp" es una marca de su respectivo dueño; acá "ws" se usa solo
> como abreviatura genérica. ws2book únicamente *lee* la base local que WhatsApp Desktop ya
> guarda en tu máquina; no se conecta a los servidores de WhatsApp ni automatiza la app.
> Puede dejar de funcionar si WhatsApp cambia su esquema local.

## Por qué

En los grupos de WhatsApp llegan invitaciones todo el tiempo — como texto o como flyers — y
casi nunca terminan en la agenda. Las herramientas en la nube implicarían subir chats
privados. ws2book mantiene todo local: un único binario de Swift autocontenido (sin
dependencias externas), un modelo local para la "inteligencia" y tu aprobación explícita
antes de que algo llegue al calendario.

## Cómo funciona

```
Base de WhatsApp Desktop ──solo lectura──► heurística ──► LLM local ──► eventos ──► Calendario
(ChatStorage.sqlite)                        (filtro)       (Ollama)     (tu base)   (con tu OK)
        │                                                                   ▲
        └─ flyers (imagen) ──► OCR (Vision) ─────────────────────────────────┘
```

1. **Ingesta solo lectura.** Lee incrementalmente los mensajes nuevos de los chats de tu
   lista blanca (cursor por chat, idempotente por id de mensaje). Nunca escribe en WhatsApp.
2. **Heurística (etapa 1).** Un filtro barato deja solo mensajes con señal temporal / de
   agendamiento, para no llamar al modelo sobre ruido.
3. **OCR de flyers.** Las imágenes de eventos pasan por el OCR de Vision y entran al pipeline.
4. **Extracción con LLM (etapa 2).** Un modelo local (Ollama, por defecto
   `qwen2.5:3b-instruct`) convierte cada candidato en un evento estructurado (título,
   inicio/fin, lugar), resolviendo fechas relativas contra la fecha del mensaje.
5. **Revisar y agendar.** La app de escritorio muestra los eventos, el flyer, el texto del
   mensaje, un resumen con IA de la conversación alrededor, y un botón "Agendar" (con
   deduplicación por mensaje para que nada se agende dos veces).

## Características

- 🔒 **Local y privado** — los mensajes no salen de tu Mac; solo los eventos elegidos van al
  calendario.
- 📦 **Standalone** — un solo binario de Swift, sin dependencias externas (solo frameworks
  del sistema).
- 🧠 **Heurística + LLM local** — filtro barato primero, modelo local después para precisión.
- 🖼️ **OCR de flyers** — lee fechas/lugares de imágenes de eventos (Apple Vision).
- 🖥️ **App nativa de macOS** — lista blanca, lista de eventos, panel de flyer/contexto,
  resumen con IA y agendado.
- 🧩 **Deduplicación** — el mismo evento reenviado por varios grupos se colapsa en una fila.
- 📆 **Calendario de Apple** — agrega con una marca estable para que los re-escaneos no
  dupliquen.
- 🔌 **Servidor MCP** — expone tu propia base de eventos a un agente (JSON-RPC sobre stdio,
  sin SDK).

## Requisitos

- macOS 13+.
- Swift 6.1+ (viene con las Command Line Tools de Xcode).
- [Ollama](https://ollama.com) corriendo local con un modelo descargado, p. ej.:
  ```bash
  ollama pull qwen2.5:3b-instruct
  ```
- **Acceso total al disco** para el binario/app (para leer el Group Container de WhatsApp).
- **Acceso al Calendario** (se pide al agendar por primera vez; la app está empaquetada para
  que el permiso persista).

## Build

```bash
swift build -c release
```

El binario queda en `.build/release/ws2book`. Para armar el **bundle de la app** (necesario
para que el permiso de Calendario persista y para lanzar la GUI):

```bash
./scripts/make-app.sh
```

Esto genera `ws2book.app`. Movelo a `/Applications` y dale Acceso total al disco en
**System Settings → Privacy & Security → Full Disk Access** antes de la primera corrida.

## La app de escritorio

Abrí `ws2book.app` (o `ws2book ui`). Ventana única, tres paneles:

- **Lista blanca (izq.)** — solo se muestran los chats que elegiste (privacidad). "Editar"
  abre un diálogo con todos los chats ordenados por actividad, para tildar cuáles analizar.
- **Eventos (centro)** — eventos próximos. Toggles "Ocultar agendados" y "Pasados". El botón
  de refrescar escanea, extrae y recarga de una.
- **Flyer / detalle (der.)** — el flyer (tamaño celular), OCR / texto del mensaje, y la
  conversación alrededor con un **resumen con IA** on-demand para decidir si es real o ruido.

## CLI

El mismo binario es también una CLI:

```bash
ws2book chats [--min N]      # lista chats para armar la lista blanca
ws2book scan                 # una pasada de ingesta incremental y termina
ws2book extract [--limit N]  # corre el extractor LLM sobre candidatos pendientes
ws2book run                  # modo servicio: ingesta continua (FSEvents + sondeo)
ws2book mcp                  # servidor MCP sobre stdio
ws2book ui                   # abre la app de escritorio
ws2book doctor               # diagnostica resolución de media/OCR
ws2book version
```

### Lista blanca

Solo se procesan los chats de la lista blanca. Copiá el ejemplo y editalo (la app también la
maneja desde la UI):

```bash
cp config/whitelist.example.json whitelist.json
ws2book chats   # mirá los PK / nombres y completá whitelist.json
```

`whitelist.json` está en `.gitignore` (contiene nombres de contactos).

### Servidor MCP

`ws2book mcp` expone tu propia base de eventos como servidor MCP (JSON-RPC 2.0 sobre stdio),
en Swift puro sin dependencias — sigue siendo el mismo binario único. Solo lee tu base, nunca
el origen de WhatsApp. Tools: `buscar_mensajes`, `listar_eventos`, `estado`.

```json
{
  "command": "/ruta/al/ws2book",
  "args": ["mcp"],
  "env": { "WS2BOOK_DATA": "/ruta/a/ws2book.sqlite" }
}
```

### Servicio (launchd)

`ws2book run` reacciona a los cambios del `-wal` de WhatsApp vía FSEvents (con sondeo de
respaldo) e ingesta los mensajes nuevos de la lista blanca. La extracción (`extract`) es un
paso aparte que podés correr o agendar. Mirá `launchd/com.dmassei.ws2book.plist` como
plantilla de LaunchAgent — completá los marcadores `{{...}}`, copiala a
`~/Library/LaunchAgents/` y hacé `launchctl load`. Dale Acceso total al disco al binario
instalado.

## Configuración (variables de entorno)

| Variable | Default | Para qué |
|---|---|---|
| `WS2BOOK_SOURCE` | Group Container de WhatsApp | Ruta al `ChatStorage.sqlite` de origen (override de dev). |
| `WS2BOOK_DATA` | `~/Library/Application Support/ws2book/ws2book.sqlite` | Base propia de ws2book. |
| `WS2BOOK_WHITELIST` | `./whitelist.json` o `~/.config/ws2book/whitelist.json` | Archivo de lista blanca. |
| `WS2BOOK_PROVIDER` | `ollama` | Proveedor LLM: `ollama` (local) o `anthropic`. |
| `WS2BOOK_MODEL` | `qwen2.5:3b-instruct` | Nombre del modelo. Probá `qwen2.5:7b` para más precisión. |
| `WS2BOOK_OLLAMA_URL` | `http://localhost:11434` | Endpoint de Ollama. |
| `ANTHROPIC_API_KEY` | — | Requerida con `WS2BOOK_PROVIDER=anthropic`. |
| `WS2BOOK_MIN_CONFIDENCE` | `0.6` | Descarta eventos por debajo de esta confianza. |
| `WS2BOOK_SCAN_DAYS` | `45` | Cuántos días atrás cubre la ventana de cada escaneo. |
| `WS2BOOK_PAST_DAYS` | `7` | Hasta cuántos días atrás muestra el toggle "Pasados". |
| `WS2BOOK_CONTEXT_GAP_MIN` | `180` | Minutos de silencio que marcan el corte de tema en la ventana de contexto. |

### Correr contra una copia local (desarrollo)

```bash
WS2BOOK_SOURCE="$PWD/ChatStorage.sqlite" \
WS2BOOK_DATA="$PWD/dev.sqlite" \
WS2BOOK_WHITELIST="$PWD/whitelist.json" \
./.build/debug/ws2book scan
```

## Privacidad

- La base de WhatsApp se abre **solo lectura**; ws2book nunca le escribe ni le hace
  checkpoint.
- El contenido de los mensajes lo analiza un modelo **local**; no se sube nada (salvo que
  elijas explícitamente el proveedor Anthropic).
- Solo los eventos que **vos** aprobás se escriben en el Calendario de Apple.
- Tu `whitelist.json` real y cualquier copia de la base de WhatsApp están en `.gitignore` y
  nunca deben commitearse — contienen nombres de contactos y mensajes privados.

## Licencia

[MIT](LICENSE) © Daniel Massei.
