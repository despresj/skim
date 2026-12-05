# Offline document audio

Skim's imported-PDF model owns an optional audiobook. This is durable user
content, not the 30-day Read Aloud cache.

```text
Application Support/Documents/<document UUID>/
  source.pdf                 retained PDF, when the user keeps it
  normalized.txt             approved full document text
  audio/
    manifest.json            resumable logical-track playlist
    001.aac
    002.aac
    ...
```

The approved `ReadItem` section bodies are the common canonical source. PDF
reading order, proof edits, repeated-furniture exclusion, and conservative line
repair therefore happen before audio normalization. The audiobook path does not
reparse the PDF and does not alter Skim tokenization, ORP, pacing, or reader
position behavior.

Each manifest entry records its deterministic normalized-text hash, byte count,
audio hash, duration, and completion state. A chunk is published complete only
after its file is atomically saved and media duration is valid. Relaunching,
cancelling, losing connectivity, or receiving a rate limit keeps completed
chunks. A corrupt or missing chunk alone is marked pending and regenerated.

Playback verifies the manifest and every local chunk, then constructs an
`AVQueuePlayer` playlist from file URLs. It makes no request to the speech proxy
or OpenAI.

## Production speech proxy

Release builds never use an OpenAI key from the app. Configure the HTTPS proxy
endpoint with the `SKIM_SPEECH_PROXY_URL` Xcode build setting; XcodeGen injects
it into `SkimSpeechProxyURL` in Info.plist. The value is an endpoint URL, not a
secret.

The app sends:

```http
POST <SKIM_SPEECH_PROXY_URL>
Content-Type: application/json
Accept: audio/aac

{
  "model": "gpt-4o-mini-tts",
  "input": "<one semantic chunk, at most 3000 characters>",
  "voice": "marin",
  "instructions": "Read clearly and naturally. Preserve section and paragraph pauses.",
  "response_format": "aac"
}
```

The endpoint must:

1. Authenticate the installation/user with a deployment-owned mechanism such as
   an existing signed session or verified App Attest assertion. Do not put a
   reusable proxy bearer secret in the iOS bundle.
2. Enforce per-user and per-device quotas and rate limits.
3. Reject unknown fields, inputs over 3,000 characters, non-allowlisted models,
   voices, instructions, and response formats.
4. Read `OPENAI_API_KEY` only from server secret storage.
5. Call `POST https://api.openai.com/v1/audio/speech` with that server-side key.
6. Return the successful audio bytes as `audio/aac`.
7. Preserve meaningful `401`, `403`, and `429` statuses; forward `Retry-After`
   when present; map other upstream failures to a non-2xx response without
   returning credentials or sensitive logs.

The endpoint's authentication layer is deployment-specific and remains the one
piece that must be deployed before a production build can generate audio. Audio
already generated on a development build or through a configured proxy remains
fully offline.

## Local development

There are two supported paths:

- Proxy path: add `SKIM_SPEECH_PROXY_URL=https://...` to the Xcode scheme's
  environment variables and run Skim.
- Debug BYOK path: leave the proxy URL unset, open **Settings → AI Features**,
  and save a development OpenAI key in iOS Keychain. Direct OpenAI speech
  requests are compiled as the Debug fallback only. Release builds without a
  proxy report a clear configuration error.

No audio-generation test calls OpenAI. Unit tests use a mock
`SpeechGenerationService` with deterministic local bytes and durations.

## Manual verification

1. Import a long PDF and approve its Proof/sections.
2. In Reads, tap **Generate Audio** on the PDF.
3. Wait for **Listen** and note the saved file size.
4. Kill Skim.
5. Enable airplane mode.
6. Reopen Skim, open Reads, and tap **Listen**.
7. Verify continuous playback, seek, ±15 seconds, speed, background playback,
   and Lock Screen controls.
8. Use **Remove downloaded audio** and verify the PDF and reading progress remain.

