# Private voice notes

Private voice notes attach one optional recording to a consumed physical drink. Sipped requests
microphone permission only when **Record Voice Note** is selected; browsing and playback do not
request it. Recordings are AAC audio in an M4A container, limited to five minutes and 8 MiB.

The editor stages new audio in memory. Saving the drink commits the Can mutation and the V9
`VoiceNoteAttachment` in the same SwiftData transaction. Cancel, replacement, interruption,
deactivation and failed validation remove temporary files and leave the committed recording
unchanged. Playback supports pause, resume, restart and scrubbing in both the editor and Drink
Detail. Recording is never transcribed, uploaded to a third party or continued in the background.
When recording stops, Sipped captures elapsed time before closing the `AVAudioRecorder` for the
progress display; `currentTime` is no longer reliable after `stop()`.
The closed file is then decoded completely as AAC on a background worker, using small PCM buffers.
An MPEG-4 header alone is insufficient: empty streams, truncation, unsupported audio and decoding
errors fail validation. Newly recorded notes use decoded duration, so a lagging UI timer cannot
invalidate automatic completion. Decoded media must stay within five minutes, with a 250 ms
tolerance for recorder timing and AAC padding. Archived metadata must agree with decoded duration
within that tolerance; an accepted overrun is stored as 300,000 ms.
The editor disables saving and further recording while validation is pending. Cancelling or closing
the editor cancels validation, removes the temporary file and prevents late audio publication.

## Sync and deletion

Each attachment has a deterministic identity derived from the owning Can `syncID`, an independent
revision, a monotonic mutation revision, duration and externally stored audio bytes. Removal keeps
a metadata-only tombstone rather than simply dropping the row. This lets a newer deletion win over
a delayed older CloudKit asset and prevents deleted audio from reappearing.

Concurrent Can edits use the existing three-way merge boundary. A voice-note change merges with
independent text or rating edits; two different voice-note changes surface the normal **Keep Mine**
or **Use iCloud Version** choice. Deleting the physical drink removes its attachment row as part of
the same transaction.

## Backup contract

Backup v18 stores active audio beneath `audio/voice-<can-sync-id>-<sha256>.m4a` and records its
duration, revision, mutation revision and removal state in `collection.json`. Restore validates the
safe path, encoded size, AAC decodability of the entire stream and actual duration during background
analysis. Restore rechecks staged audio and its metadata on a worker before publishing imported
preferences or notification history, and again before creating the commit context. Missing or
mismatched staged notes reject the restore instead of silently removing healthy local audio.
Valid archived duration metadata within 250 ms of decoded duration stays unchanged, preserving exact
re-imports; removed-note tombstones contain no audio and have zero duration. The synchronous internal
restore compatibility API also checks audio before mutation; the app uses the asynchronous flow.
V13–v17 backups remain readable and contain no voice-note intent. Exact v18 re-imports are no-ops; explicit
replacement with no voice note writes a tombstone when local audio existed.

See [Voice-note validation verification](VOICE_NOTE_VALIDATION_VERIFICATION.md) for local commands,
test results and the physical-device verification boundary for issue #290.
