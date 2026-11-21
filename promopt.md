# Build: Live AI Speaking Practice for German & English learners

You are building a complete, production-quality web app, not an MVP. Nothing is "done" until it runs, is exposed publicly, and passes every check in the Definition of Done below. Work autonomously. Do not stop to ask me questions unless something is truly blocked (e.g., a missing key). Do not fake anything: no mock responses, no placeholder copy, no lorem ipsum, no TODOs left in code.

## 1. What the product is

A website where a learner speaks out loud with an AI conversation partner in real time and gets useful feedback. No sign up, no sign in, no accounts: open the page, choose settings, press start, talk.

- **Target languages:** German (primary, default) and English. Both must work fully end to end.
- **Interface language:** English and German UI, switchable. Default to German UI when target language is German.
- **Audience:** learners from A1 to C1.

## 2. Keys and secrets

I will provide two keys in `.env` at the project root:

```
GEMINI_API_KEY=...
DEEPGRAM_API_KEY=...
PORT=8081
```

- Create `.env.example` with the same names and empty values.
- Keys stay on the server. The browser never sees them. Every external API call goes through the backend.
- On startup, run a smoke test against both APIs (one tiny Deepgram request, one tiny Gemini text request, one tiny Gemini TTS request). If a key is missing or invalid, fail with a clear log message.

## 3. Use the Website-SKILL for all design and frontend work

1. Clone https://github.com/muhammad-deve/Website-SKILL into a temp folder, run `npm ci`, then install it into this project:
   `node tools/install.mjs --agent claude --target .`
2. Read the installed skill files, starting with the `design-orchestrator` SKILL.md and the `web-design` entrypoint, and follow their workflow exactly: choose a design direction for this product and audience, retrieve only the relevant guidance, implement, then audit and revise using the skill's browser tooling (screenshots, axe accessibility, overflow checks, flow tests) at widths 320, 390, 768, 1280, 1440 and 1920.
3. Install Playwright Chromium for the audits: `npx playwright install chromium`.
4. Look at the screenshots yourself and fix what looks wrong. Automated passes alone are not a visual review.

Design rules on top of the skill: no generic AI look (no purple/blue gradients, no glassmorphism, no emoji as icons, no stock "hero + 3 feature cards" layout). Real, specific copy written for language learners. It must feel calm and focused while speaking: the conversation is the main thing on screen.

## 4. Stack

- **Backend:** Go (latest stable), `net/http` or Echo, WebSockets with `github.com/coder/websocket`. One binary.
- **Frontend:** TypeScript + Vite (vanilla TS or a light framework of your choice), built to static files and embedded into the Go binary with `embed`.
- **Serve everything on port 8081** (from `PORT`). Same origin for page, API and WebSocket.
- No database. Keep sessions in memory. Save the learner's settings and past session summaries in `localStorage` only.

## 5. The real-time voice pipeline

```
Browser mic -> AudioWorklet (16 kHz linear16 PCM) -> WS -> Go session
Go session -> Deepgram Nova-3 live WS (transcript + word timestamps)
           -> Gemini text model, streamed (conversation partner's next reply)
           -> split into sentences -> Gemini TTS per sentence (PCM)
           -> WS -> browser audio queue (Web Audio) -> speaker
```

**Microphone (browser)**
- `getUserMedia` with `echoCancellation`, `noiseSuppression`, `autoGainControl` on.
- AudioWorklet downsamples to 16 kHz mono linear16 and sends ~20–40 ms frames.
- Build the WebSocket URL from `location` (`wss:` on https, `ws:` on http). Never hardcode hosts.
- Resume the `AudioContext` on the user's first click (required on iOS Safari).

**Speech-to-text: Deepgram Nova-3 live streaming**
- Parameters: `model=nova-3`, `language=de` or `en` from the session, `encoding=linear16`, `sample_rate=16000`, `interim_results=true`, `smart_format=true`, `punctuate=true`, `filler_words=true`, `endpointing=300`, `utterance_end_ms=1000`, `vad_events=true`.
- Show interim transcript live under the user's bubble.
- Decide the user finished their turn using `UtteranceEnd` plus final results, not endpointing alone, so short thinking pauses don't trigger a reply.
- Send KeepAlive messages while the partner is speaking so the Deepgram socket doesn't close.

**Conversation partner: Gemini text model**
- Use the fastest current Gemini Flash or Flash-Lite text model. Check Google's docs for the exact current model ID and make it configurable with `GEMINI_CHAT_MODEL`.
- Stream the response. Keep replies short and spoken-style (1–3 sentences), end with a question or prompt that keeps the learner talking, and match the CEFR level (vocabulary, sentence length, speaking speed).
- German mode: respect the chosen register (du or Sie). Correct naturally inside the conversation when the learner makes a clear mistake (recast, don't lecture), unless the learner turned corrections off.
- Keep full conversation history per session, and cap the context so long sessions stay fast.

**Text-to-speech: `gemini-3.8-flash-lite-tts`**
- Send one sentence per request as soon as Gemini's text stream completes that sentence. Don't wait for the full reply.
- Request raw PCM (`AUDIO_L16`) so chunks stream straight to the browser without WAV-header parsing; the browser plays them gap-free in order.
- The TTS model reads input text verbatim. Put any tone/style direction in `speech_metadata`, never in the text.
- Use the voice the learner selected for the whole session.

**Barge-in**
- If the learner starts speaking while the partner is talking (Deepgram `SpeechStarted` or a client-side energy VAD), immediately stop playback, cancel the in-flight Gemini text and TTS requests, and listen.

**Latency**
- Log per turn: end of user speech → final transcript → first LLM token → first TTS audio → first sound in browser.
- Target: under 1.5 s from end of user speech to first audio, measured p50. Optimise until you hit it (connection reuse, sentence streaming, HTTP/2 keep-alive to Google, warm-up request at session start).

**Reliability**
- Handle Gemini 429/5xx with short backoff and retry. If it still fails, show a clear, friendly message in the UI ("The voice service is busy, try again in a moment") instead of hanging silently.
- Reconnect the Deepgram socket automatically if it drops mid-session.
- Hard limits: 20 min max per session, per-IP rate limit, max message sizes, same-origin only.

## 6. Voice selection (must be instant)

- Offer a curated set of 6–8 Gemini TTS prebuilt voices per target language (mixed male/female, clearly distinct). Label each with a human name and a short description ("calm, warm", "fast, energetic").
- **Previews must play instantly:** on first server start, if missing, generate a short preview clip for every voice in every language with Gemini TTS (a natural sentence in that language, e.g. "Hallo! Schön, dass du da bist. Worüber möchtest du heute sprechen?") and save it as a static file under `web/public/voices/{lang}/{voice}.wav` (or Opus/MP3 if smaller). Commit nothing secret. The UI plays these files directly when a voice is clicked, with no API call.
- Also pre-generate and cache each voice's opening greeting per language, so the session starts talking instantly when the learner presses Start.

## 7. Features (all fully working)

1. **Setup screen:** target language (Deutsch default / English), level (A1–C1), voice picker with instant preview, du/Sie toggle (German), corrections on/off, practice mode.
2. **Practice modes:**
   - Free conversation (learner picks a topic or gets a suggested one)
   - Role-plays with realistic scenarios. German: Bäckerei, Arzttermin, Wohnungsbesichtigung, Bewerbungsgespräch, Behörde/Bürgeramt, Restaurant. English: job interview, restaurant, doctor, travel, small talk.
   - Exam practice: Goethe-Zertifikat speaking (B1/B2 format) for German, IELTS Speaking Parts 1–3 for English. Your Go code drives the exam structure and timers. The LLM only phrases the questions.
3. **Live session screen:** clear state indicator (listening / thinking / speaking), live two-sided transcript, a mute and an end button, a timer, keyboard shortcut (Space to mute/unmute).
4. **End-of-session report**, generated from the full transcript by Gemini (text):
   - mistakes with the corrected version and a one-line explanation
   - useful new vocabulary/phrases from the session, with translations
   - fluency stats computed in Go from Deepgram word timestamps: words per minute, number and length of long pauses (>1 s), filler-word rate
   - an overall level estimate (CEFR) with 2–3 specific tips
   - saved to `localStorage`, viewable in a "Past sessions" list
5. **Mic permission flow:** explain why, handle denial gracefully, show an input-level meter so the learner knows the mic works before starting.
6. Fully responsive, works on mobile Chrome and iOS Safari, keyboard accessible, no serious axe violations.

## 8. Run it and expose it publicly with GoPort

1. Build the frontend, build the Go binary, run it on port 8081, and keep it running in the background (tmux, systemd or nohup) so it survives this session.
2. Expose it with my tunnel tool GoPort (https://goport.uz). Run `goport --help` first to see the exact commands and whether login is needed, then: `goport http 8081`.
3. Give me the public URL.
4. **Verify through the public URL, not only localhost:**
   - the page loads over **HTTPS** (browsers block the microphone on plain HTTP; if GoPort gives only HTTP, tell me clearly)
   - the WebSocket connects through the tunnel and audio flows both ways
   - voice previews play

## 9. Definition of Done (check every item, then report)

- [ ] `go vet` and `go test ./...` pass; frontend builds with zero TypeScript errors.
- [ ] End-to-end test with Playwright in Chromium using a fake mic: launch with `--use-fake-ui-for-media-stream --use-fake-device-for-media-stream --use-file-for-fake-audio-capture=<file.wav>`. Generate one German and one English test WAV of a learner speaking (Gemini TTS is fine). For each language: start a session, confirm the transcript appears, the partner replies with audio, and the end-of-session report renders with real content.
- [ ] Barge-in test: the partner's audio stops when the fake mic starts speaking.
- [ ] Every voice preview file exists and plays.
- [ ] Measured latency p50 under 1.5 s (print the per-stage log from a real session).
- [ ] The skill's audits pass at all six widths: no overflow, no serious axe issues, and you reviewed the screenshots yourself.
- [ ] Works through the public GoPort URL over HTTPS.
- [ ] `README.md` with setup, `.env`, run and deploy steps, plus a `Makefile` (`make dev`, `make build`, `make run`).

At the end, report: the public URL, the measured latencies, the screenshots you reviewed, and an honest list of anything that is not perfect yet.