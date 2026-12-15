#!/usr/bin/env bash
# Generates the Android platform folder for mobile_app and applies the settings this app needs.
# Run from the repo root:  bash scripts/bootstrap_mobile.sh
set -euo pipefail
command -v flutter >/dev/null || { echo "Flutter SDK not found on PATH"; exit 1; }
cd "$(dirname "$0")/../mobile_app"
if [ -d android ]; then echo "android/ already exists; skipping flutter create"; else
  tmp="$(mktemp -d)"
  flutter create --project-name cognitive_care --org in.ner.cognitivecare --platforms=android "$tmp/app"
  cp -r "$tmp/app/android" ./android
  [ -f "$tmp/app/.metadata" ] && [ ! -f .metadata ] && cp "$tmp/app/.metadata" .metadata
  rm -rf "$tmp"
fi
if command -v python3 >/dev/null; then
  python3 ../scripts/patch_android.py android
else
  echo "python3 not found: apply the manual Android steps in docs/MOBILE_SETUP.md"
fi
flutter pub get
echo "Done. Next: flutter analyze && flutter test"
