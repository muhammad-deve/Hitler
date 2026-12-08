# Sprechzeit

Live speaking practice for learners of **English, Spanish, Chinese, German and Russian** (CEFR A1–C2, or Auto).
Learners talk out loud with an AI conversation partner in real time and get a
feedback report at the end. There are no accounts and no sign-up. Settings and past
reports stay in the browser's `localStorage`.

- **Practice modes:**
  - Free conversation, on a topic the learner picks or one that is suggested.
  - Role-plays. German: Bäckerei, Arzttermin, Wohnungsbesichtigung,
    Bewerbungsgespräch, Bürgeramt, Restaurant. English: job interview,
    restaurant, doctor, travel, small talk.
  - Spanish, Chinese and Russian each have five role-plays set in their own
    countries (see `back/internal/catalog/lang_*.go`).
  - Exam simulations: IELTS Speaking (Academic or General Training), DELE B1/B2
    (Spanish), HSKK intermediate/advanced (Chinese), Goethe-Zertifikat B1/B2 Sprechen
    and ТРКИ-1/2 (Russian). Picture tasks use written scenes instead of photos.
    The Go server drives the parts and their timers; the model only phrases the
    questions.
- **Partner settings:** level Auto or A1–C2, 9 voices per language (one recommended default) with instant
  previews, du/Sie for German, and corrections on or off. With corrections on, the partner
  recasts mistakes naturally instead of lecturing.
- **Live screen:** a listening/thinking/speaking indicator, a two-sided
  transcript with interim results, mute (Space), end, a session timer and
  barge-in (start talking and the partner stops).
- **Report:** mistakes with corrections and explanations, useful phrases with
  translations, a CEFR estimate with tips, and fluency stats computed from word
  timestamps (words per minute, pauses over 1 s, filler rate).
- **Interface in 30 languages** (English by default), picked from a searchable
  menu in the header. Arabic, Persian and Urdu are right-to-left. The report is
  written in the interface language. Translations live in
  `front/src/locales/dict/`; see `front/src/locales/TRANSLATING.md`, and run
  `node tests/ui-languages.mjs` from `front/` to check every language at phone
  and desktop widths.

## Architecture

```
Browser mic ─ AudioWorklet (16 kHz linear16, 20 ms frames) ─ WebSocket ─┐
                                                                         │ Go session (one per learner)
              Deepgram Nova-3 live ◄─────────────────────────────────────┤  · turn-taking: speech_final starts a
              (interim + final, word timestamps, VAD events)             │    speculative reply, UtteranceEnd
                                                                         │    commits it (thinking pauses never
              Claude text (streamed) ─► sentence splitter ─► Gemini TTS  │    trigger a reply)
              per sentence, streamed raw PCM (AUDIO_L16, 24 kHz) ────────┤  · barge-in, exam timers, report
                                                                         │
Browser speaker ◄─ Web Audio gap-free queue ◄────────── WebSocket ◄──────┘
```

- One Go binary serves the page, the JSON API (`/api/config`, `/api/latency`,
  `/api/health`), the voice previews (`/voices/…`) and the WebSocket (`/ws`), all
  on `PORT` (8080). The frontend is TypeScript + Vite, built to static files and
  embedded with `go:embed`. In development the Vite server runs on 8081 and
  proxies `/api`, `/voices` and `/ws` to the backend.
- API keys stay on the server. The browser only talks to its own origin, and the
  WebSocket rejects other origins.
- There is no database. Sessions live in memory. Limits: 20 minutes per session,
  2 concurrent sessions and 20 starts per hour per IP, a request rate limit,
  64 KB control messages and 16 KB audio frames.
- Voice previews (MP3) and each voice's opening greeting (raw PCM) are generated
  once with Gemini TTS at first start. Clicking a voice plays a static file, and
  a session starts talking immediately from the cached greeting.

| Path | What |
| --- | --- |
| `back/main.go` | Startup: `.env`, API smoke tests, asset generation, HTTP server |
| `back/internal/session` | Live session: turn-taking, LLM → TTS pipeline, barge-in, exam phases, latency log, report |
| `back/internal/claude` | Claude client for replies and the report; on failure the session uses Gemini |
| `back/internal/gemini` | Gemini REST client: streamed chat, JSON output, streamed TTS, retries and hedged requests |
| `back/internal/deepgram` | Deepgram live client with KeepAlive and automatic reconnect |
| `back/internal/catalog` | Voices, scenarios, exams, topics, level guidance |
| `back/internal/speech` | Sentence splitter, fluency statistics |
| `back/internal/server` | Routes, same-origin check, per-IP limits, security headers |
| `front/src` | UI: setup, live session, report, past sessions |
| `front/public/worklets/mic-processor.js` | Microphone capture and downsampling |
| `front/tests` | Fake-microphone end-to-end test and its fixture generator |

## Setup

The backend and frontend live in their own repositories, linked here as Git
submodules: `back/` is
[sprechzeit-back](https://github.com/muhammad-deve/sprechzeit-back) and `front/`
is [sprechzeit-front](https://github.com/muhammad-deve/sprechzeit-front). Clone
with both:

```sh
git clone --recurse-submodules git@github.com:muhammad-deve/Hitler.git
# in an existing clone: git submodule update --init
```

Commit changes inside `back/` or `front/` and push them there first, then commit
the updated submodule pointer here.

Requirements: Go 1.25+, Node 22+, and API keys for
[Gemini](https://aistudio.google.com/apikey) and
[Deepgram](https://console.deepgram.com).

```sh
cp .env.example back/.env   # or keep .env at the project root; both are read
# fill in GEMINI_API_KEY and DEEPGRAM_API_KEY, and optionally CLAUDE_API_KEY
make run                    # backend :8080 + frontend :8081 → http://localhost:8081
```

Or start each half on its own, in two terminals:

```sh
cd back && make run         # Go server on :8080
cd front && make run        # Vite on :8081, proxies to :8080 (BACKEND_URL to change)
```

`make serve` builds the single binary and runs it on :8081 (page + API in one process).

`.env` variables:

| Variable | Default | |
| --- | --- | --- |
| `GEMINI_API_KEY` | (required) | TTS, and the fallback for replies and the report |
| `DEEPGRAM_API_KEY` | (required) | Live speech-to-text |
| `CLAUDE_API_KEY` | | Generates replies and the report. Empty: Gemini generates them |
| `CLAUDE_CHAT_MODEL` | `claude-haiku-5-5` | Conversation partner (thinking off). If it fails or produces no text within 3 s, Gemini answers |
| `CLAUDE_REPORT_MODEL` | `claude-sonnet-5-5` | End-of-session report. If it fails or takes over 30 s, Gemini writes it |
| `PORT` | `8080` | Page, API and WebSocket |
| `GEMINI_CHAT_MODEL` | `gemini-3-flash-preview` | Fallback conversation partner (thinking off). Chosen by measurement: steady ~1.0–1.3 s to first token, while `gemini-3.1-flash-lite` swung between 1 s and 29 s with 503 errors on this key |
| `GEMINI_CHAT_FALLBACK_MODEL` | `gemini-3.1-flash-lite` | Used for replies and the report when the main model's quota is exhausted |
| `GEMINI_TTS_MODEL` | `gemini-3.8-flash-lite-tts` | Speech |
| `GEMINI_REPORT_MODEL` | `gemini-3-flash-preview` | Fallback report model (falls back to the chat model) |
| `MAX_SESSION_MINUTES` | `20` | Hard session limit |
| `SESSIONS_PER_HOUR_PER_IP` / `MAX_CONCURRENT_SESSIONS_PER_IP` | `20` / `2` | Abuse limits |
| `GEMINI_HEDGE_MS` | `1800` | Start a parallel second request if the first has produced nothing after this long; `0` disables (saves quota) |
| `SKIP_SMOKE_TEST` | | `1` skips the startup API checks |

At startup the server sends one tiny request to Deepgram, one to the Gemini text
model and one to Gemini TTS, plus one to Claude if its key is set. An invalid key
or an unknown model stops the server with a clear log message (for Claude it only
logs a warning, as Gemini takes over). If a service is only busy or rate-limited, the server
logs a warning and starts anyway.

> **Gemini quota:** free-tier keys allow only **10 TTS requests per day** for
> `gemini-3.8-flash-lite-tts`. A conversation needs one TTS request per spoken
> sentence, so live use needs billing enabled on the Google AI Studio project.
> Previews and greetings that fail to generate are retried automatically every
> 15 minutes.

## Development

```sh
make dev     # Go server on :8080 + Vite on :8081 (proxying /api, /voices, /ws)
make test    # go vet, go test, TypeScript check
make assets  # generate missing previews/greetings and exit
```

End-to-end test (Chromium with a fake microphone; the server must be running):

```sh
cd front
node tests/make-fixtures.mjs                  # learner WAVs via Gemini TTS (once)
npx playwright install chromium               # once
BASE_URL=http://localhost:8081 node tests/e2e.mjs
```

It checks, for German and for English, that the live transcript appears, the
partner replies with audio and the report renders with real content. It also
tests barge-in and checks that every voice preview exists and plays.
`GET /api/latency` returns per-stage p50/p90 over recent turns.

## Deploy

1. `make build` produces one self-contained binary, `back/sprechzeit(.exe)`. Run
   it from `back/` (or set `VOICES_DIR`/`CACHE_DIR`) next to its `.env`.
2. Keep it running with systemd, tmux or nohup. On Windows: `Start-Process -WindowStyle Hidden`.
3. Serve it over **HTTPS**: browsers only allow the microphone on secure
   origins. Any TLS-terminating proxy works. Forward WebSocket upgrades and the
   `Host`/`X-Forwarded-Host` headers.

Quick public URL with [GoPort](https://goport.uz):

```sh
goport http 8081      # → https://<random>.goport.uz
```

## Latency

Each turn logs these stages, measured from the end of the learner's speech:
final transcript → utterance end → first LLM token → first TTS audio → first
audio sent → first sound in the browser. What's done to keep this low:

- A speculative reply starts at Deepgram's `speech_final`. Its output is held
  until `UtteranceEnd` confirms the turn.
- Sentences go to TTS as soon as they are complete, and TTS streams raw PCM.
- One HTTP/2 connection to Google is reused and warmed at session start.
- A second, hedged request is fired if the first produces nothing after 1.8 s.
- The opening greeting is pre-generated, so the session starts talking at once.
