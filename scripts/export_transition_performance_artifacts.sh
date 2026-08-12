#!/bin/zsh

# Export the machine-readable attachments from a transition-performance xcresult. The caller owns
# both paths so local runs can use /private/tmp and CI can use RUNNER_TEMP; this script never writes
# generated evidence into the repository.
set -euo pipefail

if [[ $# -ne 2 ]]; then
  print -u2 "Usage: $0 <path-to-xcresult> <output-directory>"
  exit 64
fi

result_bundle="$1"
output_directory="$2"

if [[ ! -d "$result_bundle" ]]; then
  print -u2 "Result bundle does not exist: $result_bundle"
  exit 66
fi

mkdir -p "$output_directory"

# `export attachments` keeps the JSON emitted by XCTest together with a manifest that maps each
# exported filename back to its test, activity and original attachment name. Xcode 26 can briefly
# leave TestReport locked after xcodebuild exits, so retry that one read-only export rather than
# failing a completed CI run while the result index finishes closing.
attachment_attempt=1
while true; do
  if xcrun xcresulttool export attachments \
    --path "$result_bundle" \
    --output-path "$output_directory/attachments"; then
    break
  fi
  if (( attachment_attempt >= 3 )); then
    print -u2 "Unable to export xcresult attachments after $attachment_attempt attempts."
    exit 74
  fi
  print -u2 "Attachment export was temporarily unavailable; retrying."
  attachment_attempt=$((attachment_attempt + 1))
  sleep 1
done

# Failed UI tests can attach hundreds of megabytes of screen recording even though the transition
# contract is fully represented by its JSON samples. Filter both the files and manifest before CI
# uploads the directory so a useful failure artefact remains small enough to inspect and retain.
attachment_manifest="$output_directory/attachments/manifest.json"
filtered_manifest="$output_directory/attachments/manifest.filtered.json"
jq '
  map(.attachments |= map(select(.exportedFileName | endswith(".json"))))
  | map(select(.attachments | length > 0))
' "$attachment_manifest" > "$filtered_manifest"
mv "$filtered_manifest" "$attachment_manifest"
find "$output_directory/attachments" -type f ! -name '*.json' -delete

# The XCTest summary supplies the runner/test outcome alongside the app-clock samples. Keeping it
# as JSON makes the uploaded artefact usable without opening Xcode or scraping console text.
xcrun xcresulttool get test-results summary \
  --path "$result_bundle" \
  > "$output_directory/xcresult-summary.json"

print "Exported transition performance evidence to $output_directory"
