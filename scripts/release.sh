#!/bin/zsh
# Tests, builds and signs a release into build/. Add --publish to put it on GitHub, which offers it to everyone.
#   scripts/release.sh 0.2.0 notes.md [--publish]
set -euo pipefail
cd "$(dirname "$0")/.."
REPO="Divyatmaj/Yarrow"
[[ "${1:-}" =~ '^[0-9]+\.[0-9]+\.[0-9]+$' && -f "${2:-}" ]] || { echo "Use: scripts/release.sh 0.2.0 notes.md [--publish]" >&2; exit 2; }
VERSION="$1"; ZIP="build/Yarrow-$VERSION-apple-silicon.zip"

if [[ "${3:-}" == "--publish" ]]; then
  git fetch -q "https://github.com/$REPO.git" main
  [[ -z "$(git status --porcelain)" && "$(git rev-parse HEAD)" == "$(git rev-parse FETCH_HEAD)" ]] \
    || { echo "Publish from a clean copy of $REPO main, so the release matches the code." >&2; exit 1; }
fi
./scripts/test.sh
VERSION="$VERSION" ./scripts/build-app.sh
rm -f "$ZIP" "$ZIP.sig"
ditto -c -k --keepParent build/Yarrow.app "$ZIP"
SIGNED="$(swift scripts/update-key.swift sign "$ZIP")"; echo "$SIGNED"
grep -qF "\"${SIGNED##* }\"" Sources/YarrowCore/AppUpdate.swift || { echo "This key doesn't match the one in the app, so nobody could install this." >&2; exit 1; }
if [[ "${3:-}" == "--publish" ]]; then
  gh release create "v$VERSION" "$ZIP" "$ZIP.sig" -R "$REPO" --target "$(git rev-parse HEAD)" --title "Yarrow $VERSION" --notes-file "$2"
fi
