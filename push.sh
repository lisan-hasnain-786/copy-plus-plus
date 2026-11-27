#!/bin/bash
# Creates a new GitHub repo for copy++ and pushes this folder to it.
# Needs the GitHub CLI signed in (brew install gh && gh auth login).
# Pass --public to make the repo public; it's private by default.
set -euo pipefail
cd "$(dirname "$0")"
export PATH="/opt/homebrew/bin:$PATH"
VISIBILITY="--private"
[ "${1:-}" = "--public" ] && VISIBILITY="--public"

[ -d .git ] || git init -b main
git add -A
git commit -m "copy++: VoiceOver-first clipboard history for the Mac menu bar

Co-Authored-By: Claude Opus 5.5 <noreply@anthropic.com>
Claude-Session: https://claude.ai/code/session_01FwH5cNmFCvUXae22A3mzj3" || true

gh repo create copy-plus-plus $VISIBILITY \
  --description "VoiceOver-first clipboard history for the Mac menu bar" \
  --source=. --remote=origin --push
