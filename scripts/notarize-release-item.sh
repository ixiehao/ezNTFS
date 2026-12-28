#!/bin/zsh
set -euo pipefail

if (( $# != 3 )); then
  print -u2 "Usage: $0 <signed pkg or submission zip> <item to staple> <record directory>"
  exit 2
fi
submission="${1:A}"
item="${2:A}"
record="${3:A}"
: "${NOTARYTOOL_PROFILE:?Set NOTARYTOOL_PROFILE}"
mkdir -p -- "$record"
[[ -f "$submission" && -e "$item" ]]

json_field() {
  /usr/bin/python3 -c 'import json, sys; print(json.load(sys.stdin)[sys.argv[1]])' "$1"
}

# A saved submission ID allows the same artifact to be checked again without
# uploading it again. Keep the initial hash separate from the stapled bytes.
if [[ -f "$record/submission.json" ]]; then
  id="$(json_field id < "$record/submission.json")"
  if [[ -f "$record/stapled.sha256" ]]; then
    /usr/bin/shasum -a 256 -c "$record/stapled.sha256"
    xcrun stapler validate -v "$item"
    exit 0
  fi
  /usr/bin/shasum -a 256 -c "$record/submission.sha256"
else
  /usr/bin/shasum -a 256 "$submission" > "$record/submission.sha256"
  xcrun notarytool submit "$submission" --keychain-profile "$NOTARYTOOL_PROFILE" \
    --output-format json > "$record/submission.tmp"
  id="$(json_field id < "$record/submission.tmp")"
  /bin/mv "$record/submission.tmp" "$record/submission.json"
fi
print -r -- "Notary submission $id: ${submission:t}"

# The service keeps processing after a client timeout. Poll the saved ID so
# temporary connection failures do not trigger duplicate submissions.
delay=15
while true; do
  if xcrun notarytool info "$id" --keychain-profile "$NOTARYTOOL_PROFILE" \
      --output-format json > "$record/status.tmp"; then
    /bin/mv "$record/status.tmp" "$record/status.json"
    status_value="$(json_field status < "$record/status.json")"
    print -r -- "$id: $status_value"
    case "$status_value" in
      Accepted|Invalid|Rejected) break ;;
      'In Progress') ;;
      *) print -u2 "Unrecognized notary status: $status_value"; exit 1 ;;
    esac
    delay=30
  else
    print -u2 "Unable to query $id; retrying in $delay seconds."
  fi
  sleep "$delay"
done
for attempt in {1..6}; do
  if xcrun notarytool log "$id" --keychain-profile "$NOTARYTOOL_PROFILE" "$record/log.json"; then
    break
  fi
  [[ "$attempt" != 6 ]] || exit 1
  sleep 10
done
[[ "$status_value" == Accepted ]] || {
  print -u2 "Notarization failed: $record/log.json"
  exit 1
}
for attempt in {1..6}; do
  if xcrun stapler staple -v "$item" && xcrun stapler validate -v "$item"; then
    break
  fi
  [[ "$attempt" != 6 ]] || exit 1
  sleep 10
done
/usr/bin/shasum -a 256 "$submission" > "$record/stapled.sha256"
