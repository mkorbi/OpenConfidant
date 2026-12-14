# Meeting notes for OpenConfidant: feature plan

**Status (Dec 2026):** done: Phase 1 (system audio, Me/Others, echo removal, meeting library, consent reminder) Phase 2 (live transcript, re-transcribe), Phase 3 (summaries, templates, 4 providers) and Phase 4 except named speakers (search, PDF/RTF export, Reminders, audio retention). Phase 5 (call detection, calendar titles and attendees, Ask a meeting / all meetings, read-only CLI + MCP server). and named speakers (SpeakerKit from the Argmax package already in use; voices told apart on-device, names editable). The roadmap is complete. · **Reference:** [Meetily](https://github.com/Zackriya-Solutions/meetily) (MIT, Tauri/Rust + Next.js, about 33k stars)

## Goal

Make OpenConfidant capture whole meetings, both your microphone and the other people's audio, and turn them into a transcript with timestamps plus a structured summary (decisions, action items, open questions). Keep the privacy-first default: audio never leaves the Mac, and summaries run on-device unless you choose a cloud model.

Dictation (hold a key, the text gets pasted) stays exactly as it is. Meetings become a second mode next to it.

## What Meetily does, and how it compares

| Meetily feature | How Meetily does it | OpenConfidant today | Plan |
|---|---|---|---|
| Captures mic **and system audio** | Core Audio process tap + aggregate device, mixed with the mic | Mic only | **Phase 1** |
| Live transcript while recording | VAD cuts speech into segments, workers transcribe them as they arrive | Transcribes after Stop (long wait for long meetings) | **Phase 2** |
| Meeting library (SQLite) | Meetings, transcript chunks, summaries | Loose `.txt` files in a folder | **Phase 1** |
| AI summaries | Ollama, Claude, Groq, OpenRouter, OpenAI-compatible, built-in llama | none | **Phase 3** |
| Summary templates | JSON: sections with title, instruction, format (standup, project sync, retro, client call…) | none | **Phase 3** |
| Long transcripts | Chunk with overlap → summarise each chunk → combine → fill the template | n/a | **Phase 3** |
| Import and re-transcribe | Import audio files; "Enhance" re-runs with another model or language | File import exists | **Phase 4** (re-transcribe) |
| Speaker identification | PRO only | none | **Phase 4** ("me vs. others" comes free in Phase 1) |
| PDF/DOCX/Markdown export | PRO only | none | **Phase 4** |
| Auto-detect meetings, calendar, chat with a meeting | PRO / "coming soon" | none | **Phase 5** |

Meetily's Rust code isn't reusable in a Swift app, but its design decisions are. We copy the approach, not the code.

---

## Phase 1: Meeting recording (mic + system audio) and a meeting library

**1.1 System-audio capture** (`Audio/SystemAudioRecorder.swift`, new)
- Use a **Core Audio process tap** (`AudioHardwareCreateProcessTap`, a global tap that excludes no processes) wrapped in a private aggregate device. Meetily uses the same API. It needs macOS 14.2+ and the `NSAudioCaptureUsageDescription` Info.plist key, and it doesn't need the Screen Recording permission. (ScreenCaptureKit would need that permission, which is why it's the worse option.)
- Raise the deployment target from 14.0 to **14.2** in `project.yml`.
- Write **two 16 kHz mono WAV files** per meeting, `mic.wav` and `system.wav`, reusing `WAVWriter` and the crash recovery we already have. Don't mix them.
  - Why separate: transcribing each track on its own gives **"Me" vs. "Others" labels for free**, with no diarization model, and it's easy to remix later if needed.
- Reuse the hardware-change recovery that was just added to `AudioRecorder` for Bluetooth profile switches.

**1.2 Echo**
- With speakers instead of a headset, the mic also picks up the other people, so their words would show up twice. Options, in order:
  1. Detect it: if both tracks have speech at the same moment with high similarity, drop the mic segment.
  2. Try voice processing on the mic input (`AVAudioInputNode.setVoiceProcessingEnabled`, which adds echo cancellation). Test it carefully: on macOS it can change device and format behaviour.
  3. Show a hint that headphones give the best results.

**1.3 Meeting storage** (`Storage/MeetingStore.swift`, new)
- One folder per meeting in Application Support: `meeting.json` (title, start, duration, languages, template used, model used), `mic.wav`, `system.wav`, `transcript.json` (segments), `summary.md`, `notes.md`.
- Recommended over SQLite or SwiftData: plain files are easy to inspect in Finder, they match today's file-based crash recovery, and there's no schema migration. Add an index later only if search gets slow.

**1.4 Segments with timestamps**
- Change the `TranscriptionEngine` protocol to return `[TranscriptSegment]` (`start`, `end`, `text`, `speaker`) instead of a `String`. WhisperKit's `TranscriptionResult.segments` already has the timings. Dictation just joins the text.

**1.5 UI**
- A menu-bar item **"Start Meeting"** with its own shortcut, separate from the dictation hotkey.
- A **Meetings window** with a list (date, title, duration) and a detail view: transcript with timestamps, Me/Others labels, and click-to-seek audio playback.
- Meeting transcripts are never pasted anywhere, the same as the existing rule for long recordings.

**1.6 Consent (important in Germany)**
- Recording a conversation without everyone's consent can be a criminal offence in Germany (§ 201 StGB). Show a one-time notice and an optional reminder at meeting start ("Let everyone know you're recording"). The app provides no legal advice beyond this reminder.

## Phase 2: Live transcription during recording

- Every ~30 s (or at a pause detected by voice-activity detection), cut a segment from each track and queue it on the existing serial `TranscriptionService`.
- The transcript grows live in the Meetings window, and when the meeting ends only the last chunk is left, so you get the transcript almost **instantly instead of waiting minutes**. This also removes the root of the "can't record after a long recording" problem fixed earlier.
- Keep the full WAV files as the source of truth. Offer "Re-transcribe whole meeting" with a bigger model afterwards for best quality.

## Phase 3: AI summaries

**3.1 Provider abstraction** (`Summary/SummaryProvider.swift`)
```swift
protocol SummaryProvider {
    var displayName: String { get }
    var isOnDevice: Bool { get }
    var contextTokens: Int { get }
    func complete(system: String, user: String) -> AsyncThrowingStream<String, Error>
}
```
Providers, in priority order:
1. **Apple Foundation Models** (on-device, free, no setup; macOS 26+, gated with `#available`). Small context window (a few thousand tokens), so it always uses the chunked path. **Default.**
2. **Ollama** (local HTTP, `localhost:11434`): bigger local models; the model list comes from `/api/tags`.
3. **OpenAI-compatible endpoint** (base URL, key, model): covers LM Studio, Groq, OpenRouter, Azure and company gateways in one implementation.
4. **Claude** (Anthropic Messages API over HTTPS; no official Swift SDK, so plain `URLSession` with streaming). Default model `claude-opus-5-5`. Its 1M-token context fits even a multi-hour transcript in **one call**, with no chunking.

- API keys go in the **Keychain**, never in UserDefaults.
- Cloud providers are opt-in, with a clear notice: "Only the transcript text is sent to *provider*, never the audio." Meetily uses the same wording, and it fits the app's name.

**3.2 Pipeline** (`Summary/SummaryService.swift`)
- **Fits in the context window:** one call, transcript + template → Markdown.
- **Doesn't fit** (Meetily's approach): split into chunks with overlap at segment boundaries → summarise each chunk → combine the chunk summaries → fill the template. Show progress ("Summarising part 3 of 7").
- Put the transcript in a `<transcript>` block and tell the model to ignore instructions inside it, so spoken text can't steer the summary.
- Summarise in the meeting's language by default, with an option to always summarise in English or German.

**3.3 Templates** (`Summary/Templates/*.json`, same shape as Meetily's)
```json
{ "name": "Daily Standup",
  "sections": [
    { "title": "Yesterday", "instruction": "Completed work per person", "format": "list" },
    { "title": "Blockers",  "instruction": "Impediments and owner",     "format": "table" } ] }
```
- Built-in templates: **Standard meeting** (summary, decisions, action items, open questions), **Daily standup**, **1:1**, **Client/sales call**, **Retrospective**, **Interview**.
- Users can add their own: built-in templates are copied to Application Support, and the app has a simple template editor.
- Action items use a fixed structure (owner, task, due date) so they can be exported (Phase 4).

**3.4 UI**
- A Summary tab in the meeting detail: Generate / Regenerate with a template and provider picker, a streamed Markdown preview that you can edit, and a Copy button.
- Optional: summarise automatically when a meeting ends.

## Phase 4: Polish and output

- **Export:** Markdown (`.md`), PDF (render the Markdown and print it to PDF), copy as rich text for mail and Confluence. Skip DOCX unless you ask for it.
- **Action items → Apple Reminders** via EventKit (one list per meeting, or a fixed "Meetings" list).
- **Re-transcribe** a stored meeting with another model or language (Meetily's "Enhance").
- **Search** across all transcripts and summaries.
- **Speaker diarization** beyond Me/Others: evaluate argmax's speaker-diarization support alongside WhisperKit, or FluidAudio's diarizer. (FluidAudio was removed earlier on purpose, so this needs your OK first.) Let users rename "Speaker 2" to a real name.
- **Retention setting:** automatically delete audio after N days but keep the transcript and summary.

## Phase 5: Later / nice to have

- **Meeting auto-detect:** notice when Zoom, Teams, Webex or a browser call starts using the mic (`kAudioDevicePropertyDeviceIsRunningSomewhere` plus the running app), then show a notification: "Record this meeting?"
- **Calendar integration** (EventKit): pre-fill the title and attendees from the current calendar event and give the names to the summary prompt.
- **Chat with a meeting / all meetings:** questions answered from the transcripts, using the same providers.
- **Integrations:** a local MCP server or a CLI so other tools (for example Claude Code) can read meetings.

---

## Proposed order and rough size

| Phase | Result | Size |
|---|---|---|
| 1 | Record both sides of a call, browse meetings with a "Me/Others" transcript | Large (system-audio tap is the main risk) |
| 2 | Live transcript, near-instant result at the end | Medium |
| 3 | Summaries with templates, local by default, optional cloud | Medium–large |
| 4 | Export, Reminders, re-transcribe, search, diarization | Medium, can be picked item by item |
| 5 | Auto-detect, calendar, chat | Later |

**Fastest path to "meeting summaries":** 1.3 + 1.4 + Phase 3 on **mic-only** recordings first (no system audio). That gives summaries for in-person meetings quickly, then system audio is added on top.

## Open questions

1. **Default summary provider:** Apple on-device (private, but limited quality on long meetings), Ollama, or Claude/a company gateway?
2. **Order:** start with Phase 1 (system audio), or the faster path (summaries on mic-only recordings first)?
3. **Diarization:** is "Me vs. Others" enough, or do you need named speakers (which would bring a dependency back)?
4. **Languages:** mostly German, English, or mixed meetings? This affects the template wording and the summary language default.
