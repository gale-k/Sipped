# Private voice notes

Private voice notes attach one optional recording to a consumed physical drink. Sipped requests
microphone permission only when **Record Voice Note** is selected; browsing and playback do not
request it. Recordings are AAC audio in an M4A container, limited to five minutes and 8 MiB.

The editor stages new audio in memory. Saving the drink commits the Can mutation and the V9
`VoiceNoteAttachment` in the same SwiftData transaction. Cancel, replacement, interruption,
deactivation and failed validation remove temporary files and leave the committed recording
unchanged. Playback supports pause, resume, restart and scrubbing in both the editor and Drink
Detail. Recording is never transcribed, uploaded to a third party or continued in the background.
When recording stops, Sipped captures the duration before closing the `AVAudioRecorder`; this keeps
physical-device recordings valid even though `currentTime` is no longer reliable after `stop()`.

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
safe path, size, duration and MPEG-4 container marker before any model mutation. V13–v17 backups
remain readable and contain no voice-note intent. Exact v18 re-imports are no-ops; explicit
replacement with no voice note writes a tombstone when local audio existed.
