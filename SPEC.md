# WhatsappDM — lector de WhatsApp Desktop (solo lectura)

## Objetivo
Servicio chico que lee la base local de WhatsApp Desktop para Mac, detecta mensajes
nuevos y los copia a una base propia. Esa base propia es lo único que consulta el
agente (para pasar eventos a la agenda). Nunca envía mensajes ni modifica WhatsApp.

## Origen (verificado el 2026-12-07)
- Ruta: ~/Library/Group Containers/group.net.whatsapp.WhatsApp.shared/ChatStorage.sqlite
  (más -wal y -shm; los mensajes recientes viven en el -wal).
- SQLite sin cifrar, formato Core Data. Fechas en segundos desde 2001-01-01 UTC
  (sumar 978307200 para Unix).
- Tablas útiles:
  - ZWAMESSAGE: Z_PK, ZMESSAGEDATE, ZISFROMME, ZMESSAGETYPE, ZTEXT, ZFROMJID, ZTOJID,
    ZPUSHNAME, ZSTANZAID, ZCHATSESSION (-> ZWACHATSESSION.Z_PK),
    ZGROUPMEMBER (-> ZWAGROUPMEMBER.Z_PK), ZMEDIAITEM (-> ZWAMEDIAITEM.Z_PK)
  - ZWACHATSESSION: Z_PK, ZPARTNERNAME, ZCONTACTJID, ZSESSIONTYPE, ZLASTMESSAGEDATE
  - ZWAGROUPMEMBER: Z_PK, ZMEMBERJID, ZCONTACTNAME, ZFIRSTNAME
  - ZWAMEDIAITEM: ZMEDIALOCALPATH, ZTITLE, ZMOVIEDURATION
- Volumen: ~131.700 mensajes, ~1.200 chats, 120 grupos.
- ZMESSAGETYPE 0 = texto (mayoría). El resto de los códigos NO está verificado:
  mapearlos mirando datos reales antes de asumir.

## Requisitos
1. Abrir el origen SIEMPRE en solo lectura (mode=ro). No hacer checkpoint ni escribir
   en -wal/-shm. Si hay bloqueo, reintentar; nunca forzar.
2. Detección incremental: guardar el último Z_PK / ZMESSAGEDATE procesado y traer
   solo lo nuevo. Disparar por cambios en el archivo -wal (FSEvents) con sondeo de
   respaldo cada 30-60 s.
3. Base propia (SQLite) en una carpeta fuera de la de WhatsApp. Tabla de mensajes
   normalizada: id, stanza_id (único), fecha, chat, es_grupo, remitente, es_mio,
   tipo, texto, ruta_adjunto.
4. Idempotente: reprocesar no duplica (clave única por ZSTANZAID).
5. Ejecutable standalone, un solo binario, que corra como servicio de usuario
   (launchd) al iniciar sesión. Sugerido: Go con SQLite embebido.
6. El permiso de macOS para leer la carpeta de WhatsApp se le otorga solo a este
   binario, no al agente.
7. Fase 2: exponer la base propia como servidor MCP (buscar mensajes, listar
   nuevos desde X, leer chat), igual que gestor-dm.

## Pendiente de verificar
- Demora entre que llega un mensaje y aparece en la base (prueba: mandarse un
  mensaje y medir).
- Si WhatsApp tiene que estar abierto en primer plano o alcanza con que corra.
- Audios e imágenes: si los archivos quedan descargados en la Mac (para
  transcribir o leer flyers).
- Significado de cada ZMESSAGETYPE.

## Decisiones (2026-12-07, cuestionario de alcance)
- Lenguaje: **Swift** (ya instalado, binario único, Vision para OCR nativo). Reemplaza
  la sugerencia de Go del SPEC original.
- Alcance: **lector + MCP** (MCP es fase 2).
- Qué guarda la base propia: **solo lo importante, en texto**. El cursor de procesamiento
  (último Z_PK) se guarda aparte del contenido, así la detección incremental es sólida
  aunque no se guarde todo. Caveat aceptado: si cambia el criterio de importancia no se
  puede reprocesar lo viejo sin volver al origen (el -wal rota). Posible mejora futura:
  staging de texto crudo con purga a los N días.
- Pipeline de eventos: **heurística + LLM**. Etapa 1 (reglas: fechas/horas/keywords) marca
  candidatos; etapa 2 (LLM) extrae el evento estructurado solo sobre candidatos.
  Proveedor por defecto: **Ollama local** (gratis y privado, los mensajes no salen de la
  Mac; default qwen2.5:7b). Alternativa: Claude vía HTTP (WHATSAPPDM_PROVIDER=anthropic).
  Probado en vivo contra Ollama el 2026-12-07.
- Medios: **solo imágenes** (flyers con fechas). OCR **local on-demand con Vision**, solo
  sobre imágenes de chats candidatos. Audios se ignoran.
- Chats: **lista blanca** (config/whitelist.json, gitignored). Explorar con `whatsappdm chats`.
- MCP (fase 2): servidor **standalone** dentro del mismo binario — JSON-RPC 2.0 sobre stdio
  en Swift puro, SIN el swift-sdk oficial ni dependencias SwiftPM. Subcomando `whatsappdm mcp`;
  tools: buscar_mensajes, listar_eventos, estado. Probado en vivo el 2026-12-07.

### Tipos verificados (2026-12-07, contra la copia local)
- ZMESSAGETYPE: 0=texto, 1=imagen(.jpg), 2=video, 3=audio(.opus), 8=documento, 15=sticker.
- ZSESSIONTYPE: 0=individual, 1=grupo.

## Privacidad
- Los ChatStorage.sqlite* de esta carpeta son una copia de prueba con todos los
  chats: están en .gitignore; borrarlos cuando el lector funcione contra el origen.
- No registrar texto de mensajes en logs.
