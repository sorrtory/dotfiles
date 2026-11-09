#!/usr/bin/env bash
set -euo pipefail
repo=$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")/.." && pwd)
root=$(mktemp -d)
trap 'rm -rf -- "$root"' EXIT
fail() { printf 'FAIL: %s\n' "$*" >&2; exit 1; }

# Use the real backend's path formatter and text downloader, without network
# access or downloaded media. Override the binary when testing a pinned build.
gallery_dl=${GALLERY_DL_BIN:-$(command -v gallery-dl || true)}
[[ -x $gallery_dl ]] || fail 'gallery-dl must be on PATH or set GALLERY_DL_BIN'
gallery_dl=$(readlink -f -- "$gallery_dl")
mkdir -p "$root/bin" "$root/extractors" "$root/default" "$root/override" "$root/native"
ln -s "$gallery_dl" "$root/bin/gallery-dl"
cat >"$root/extractors/fixture.py" <<'PY'
from gallery_dl.extractor.common import Extractor, Message


class FixtureExtractor(Extractor):
    category = "fixture"
    subcategory = "test"
    pattern = r"fixture:(.+)"
    directory_fmt = ("fixture", "album")
    filename_fmt = "{filename}.{extension}"

    def items(self):
        data = {"filename": "item", "extension": "txt"}
        yield Message.Directory, "", data
        yield Message.Url, "text:fixture payload", data
PY

run() (
  cd -- "$1"
  shift
  PATH="$root/bin:$PATH" PROXY='' bash "$repo/scripts/bin/download.sh" \
    --using gallery-dl fixture:test -- --config-ignore -X "$root/extractors" "$@"
)

run "$root/default"
if [[ ! -f $root/default/item.txt ]]; then
  find "$root/default" -type f -printf '%P\n' >&2
  fail 'gallery downloads must land directly in the current directory'
fi
[[ $(<"$root/default/item.txt") == 'fixture payload' ]] || fail 'fixture content differs'
[[ -z $(find "$root/default" -mindepth 1 -type d -print -quit) ]] ||
  fail 'default gallery download created a subdirectory'

# An explicit exact destination wins over the wrapper's default, including
# paths with spaces. The working directory itself must remain empty.
run "$root/override" -D "$root/output folder"
[[ -f "$root/output folder/item.txt" ]] || fail 'explicit gallery destination was ignored'
[[ -z $(find "$root/override" -mindepth 1 -print -quit) ]] ||
  fail 'explicit destination left output in the current directory'

# Native backend options remain available when subdirectories are wanted.
run "$root/native" -o 'directory=["album"]'
[[ -f $root/native/album/item.txt ]] || fail 'native gallery directory option was ignored'

printf 'download gallery directory tests passed\n'
