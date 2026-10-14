# Native barcode capture

Implemented for [issue #298](https://github.com/gale-k/sipped/issues/298). Open **Fridge → Barcode →
Scan with camera**. Manual entry remains available without camera permission on every target.

## Capture and review

The iPhone adapter embeds Apple's `DataScannerViewController`, configured for EAN-13, EAN-8,
UPC-E and ITF-14 only, accurate recognition, one item, native highlights/guidance and pinch-to-zoom.
Tap the preview to focus/select a code. UPC-A is returned by Vision as EAN-13 with a leading zero;
that returned representation is preserved. Known EAN-8 and UPC-E formats remain distinct even
when their printed digits are identical. QR codes and arbitrary Code 128 payloads are excluded.

The first valid recognition produces visual and success haptic feedback and immediately stops
capture. Check the displayed digits and format against the can, then choose **Use barcode** for the
existing exact saved-record lookup. **Scan again** starts a new attempt; repeated recognitions do
not select another code or start extra lookups. Invalid/incomplete reads show feedback and leave
capture available for the next recognition. Selection does not assert product ownership.

No capture creates or edits a drink, saves a photo, uploads a frame or performs an online lookup.
The normal explicit result selection and editor Save remain the only navigation/persistence paths.
The captured code is transient and is not restored after app relaunch.

## Permission and lifecycle

Camera permission is requested only from the camera action, after the support check. Denial offers
**Open Settings**, retry and manual entry. Restrictions, unsupported hardware, runtime unavailability
and startup failure provide descriptive recovery without guessing an identifier. The system may
make the app inactive while presenting permission; return to the scanner and explicitly resume.

Every attempt has a fresh capture token. Capture, cancellation and inactivity invalidate it before
queued delegate or permission callbacks can be processed. Dismissal clears the delegate and stops
scanning. Inactivity removes the camera controller and presents **Resume scanning** on return;
it never automatically reopens a dismissed screen. A captured value can remain available for review
without keeping the camera alive. Manual recovery dismisses the camera and preserves the lookup's
existing typed draft. The iOS camera implementation is compiled out on macOS and Mac Catalyst.

Controls use the selected theme, wrapping text and a scrollable layout for Dynamic Type. The
accessible Cancel, manual, resume and captured-code review controls do not require a camera gesture.

## Camera approach and limitations

VisionKit is the initial approach, using its documented focus, zoom, guidance and highlights.
No custom torch or AVFoundation session is introduced. Move the can to avoid reflections, keep
one barcode centred, hold it still and move back if focus fails. Curvature, damaged/small codes,
motion, glare and low light may prevent recognition. Automated injection cannot establish optical
reliability. A custom capture session is justified only by measured physical trial evidence.

Apple's [scanner guidance](https://developer.apple.com/documentation/visionkit/scanning-data-with-the-camera)
and [DataScannerViewController API](https://developer.apple.com/documentation/visionkit/datascannerviewcontroller)
describe these controls and support/availability checks.

## Verification and physical trial record

`BarcodeCaptureSessionTests` exercise duplicate/late events, invalid inputs, explicit restart and
format preservation. `BarcodeScannerUITests` inject events into the same capture session in a
DEBUG-only isolated UI-test installation; production runs always use native camera availability.
Existing saved-lookup tests cover read-only resolution and ordinary editor persistence.

Record actual can trials separately from build/install/launch. For each sample record the printed
code, reported format/digits, lighting, whether it was captured, and any focus/retry problems.
Try normal light, low light and glare, then cancel and background during capture. Record the phone
model and OS. Do not generalize recognition accuracy from a small sample.

For the Monster Original trial on 2026-10-04, the user reported successful camera scanning in
normal light, low light and glare, as well as successful manual entry. The associated draft shown
in the supplied screenshots contains `5060166690007`. This is user-reported physical evidence;
it is not a measured recognition-rate benchmark or a separate capture log for each condition.
VisionKit remains the chosen approach; no focus/retry problem requiring a custom session was reported.
Build/install/launch results, trial boundaries and exact local commands are recorded in
[camera verification](BARCODE_CAMERA_VERIFICATION.md).

The later 12 October report covers three cans with three attempts each, approximately three seconds
per capture and no reported failures after adjusting the angle where needed to avoid glare. It does
not supply per-can digits/formats, counts by lighting condition or individual timings. Two barcodes
together were not tried. See the [current evidence summary](BARCODE_SCANNING.md#verification-evidence-and-remaining-limits)
and [full reliability record](BARCODE_RELIABILITY_VERIFICATION.md) for the final local checks,
separate phone build/install/launch and remaining spoken VoiceOver/live-sync limits.
