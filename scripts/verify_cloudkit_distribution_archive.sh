#!/bin/zsh

# Verify the signed product inside an Xcode archive before anyone uploads it to TestFlight.
# This script is read-only: it inspects the archive's metadata and embedded code-signing
# entitlements without modifying the archive, CloudKit, App Store Connect or any device.
set -euo pipefail

if [[ $# -ne 2 ]]; then
  print -u2 "Usage: $0 <ios|macos> <path-to-xcarchive>"
  exit 64
fi

platform="$1"
archive_path="$2"
expected_bundle_identifier="Kai.Sipped"
expected_build_number="2"
expected_cloud_container="iCloud.Kai.Sipped"

if [[ "$platform" != "ios" && "$platform" != "macos" ]]; then
  print -u2 "Platform must be either ios or macos."
  exit 64
fi

if [[ ! -d "$archive_path" || ! -f "$archive_path/Info.plist" ]]; then
  print -u2 "Archive is missing or does not contain Info.plist: $archive_path"
  exit 66
fi

# Xcode records the application path relative to Products inside every application archive.
application_path=$(/usr/libexec/PlistBuddy \
  -c "Print :ApplicationProperties:ApplicationPath" \
  "$archive_path/Info.plist")
app_path="$archive_path/Products/$application_path"

if [[ ! -d "$app_path" || \
  ( ! -f "$app_path/Contents/Info.plist" && ! -f "$app_path/Info.plist" ) ]]; then
  print -u2 "Archived application is missing: $app_path"
  exit 66
fi

# macOS applications keep Info.plist under Contents; iOS applications keep it at the bundle root.
if [[ -f "$app_path/Contents/Info.plist" ]]; then
  app_info_plist="$app_path/Contents/Info.plist"
else
  app_info_plist="$app_path/Info.plist"
fi

bundle_identifier=$(/usr/libexec/PlistBuddy -c "Print :CFBundleIdentifier" "$app_info_plist")
build_number=$(/usr/libexec/PlistBuddy -c "Print :CFBundleVersion" "$app_info_plist")
signing_identity=$(/usr/libexec/PlistBuddy \
  -c "Print :ApplicationProperties:SigningIdentity" \
  "$archive_path/Info.plist")

if [[ "$bundle_identifier" != "$expected_bundle_identifier" ]]; then
  print -u2 "Unexpected bundle identifier: $bundle_identifier"
  exit 65
fi

if [[ "$build_number" != "$expected_build_number" ]]; then
  print -u2 "Expected build $expected_build_number but found $build_number."
  exit 65
fi

# A TestFlight candidate must not be archived with a development identity.
if [[ "$signing_identity" == *"Apple Development"* ]]; then
  print -u2 "Archive uses a development signing identity: $signing_identity"
  exit 65
fi

entitlements_plist=$(mktemp -t sipped-distribution-entitlements.XXXXXX)
trap 'rm -f "$entitlements_plist"' EXIT

# codesign writes the app's effective embedded entitlements as a plist for exact verification.
/usr/bin/codesign -d --entitlements :- "$app_path" >"$entitlements_plist" 2>/dev/null

cloud_container=$(/usr/libexec/PlistBuddy \
  -c "Print :com.apple.developer.icloud-container-identifiers:0" \
  "$entitlements_plist")
cloud_service=$(/usr/libexec/PlistBuddy \
  -c "Print :com.apple.developer.icloud-services:0" \
  "$entitlements_plist")

if [[ "$cloud_container" != "$expected_cloud_container" || "$cloud_service" != "CloudKit" ]]; then
  print -u2 "Archive does not use the expected private CloudKit container."
  exit 65
fi

# The APNs key differs between iOS and macOS, but distribution archives must resolve either key
# to production so managed CloudKit imports can receive production silent notifications.
if [[ "$platform" == "ios" ]]; then
  push_environment=$(/usr/libexec/PlistBuddy -c "Print :aps-environment" "$entitlements_plist")
else
  push_environment=$(/usr/libexec/PlistBuddy \
    -c "Print :com.apple.developer.aps-environment" \
    "$entitlements_plist")
fi

if [[ "$push_environment" != "production" ]]; then
  print -u2 "Archive uses the $push_environment APNs environment instead of production."
  exit 65
fi

# Distribution products must not retain either platform spelling of the debugger entitlement.
for debugger_entitlement in "get-task-allow" "com.apple.security.get-task-allow"; do
  if get_task_allow=$(/usr/libexec/PlistBuddy \
    -c "Print :$debugger_entitlement" \
    "$entitlements_plist" 2>/dev/null); then
    if [[ "$get_task_allow" != "false" ]]; then
      print -u2 "Archive unexpectedly enables $debugger_entitlement."
      exit 65
    fi
  fi
done

print "PASS: $platform archive build $build_number uses $expected_cloud_container with Production APNs."
