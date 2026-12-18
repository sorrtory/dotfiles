#!/usr/bin/env bash
# Exercise the generated alias in a private terminal without activating it.
set -euo pipefail
repo=$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")/.." && pwd)
zshrc=$(nix build --no-link --print-out-paths \
  "$repo"'#homeConfigurations.z.config.home.file."./.zshrc".source')
root=$(mktemp -d)
reader_tmux() { tmux -S "$root/socket" "$@"; }
trap 'reader_tmux kill-server 2>/dev/null || true; rm -rf -- "$root"' EXIT

grep '^alias -- mdr=' "$zshrc" > "$root/run.zsh"
echo 'mdr "$@"' >> "$root/run.zsh"
export GLOW_CONFIG_HOME="$root"
mkdir "$root/docs"
printf '%s\n' '---' 'title: hidden' '---' '' 'Short' '' \
  'one two three four five six seven eight nine ten eleven twelve thirteen fourteen fifteen' \
  > "$root/docs/Two words.md"

wait_for_line() {
  for _ in {1..100}; do
    reader_tmux capture-pane -p > "$root/screen"
    if grep -Eq "^$1$" "$root/screen"; then return; fi
    sleep .05
  done
  cat "$root/screen" >&2
  printf 'Missing line matching %s\n' "$1" >&2
  exit 1
}

reader_tmux -f /dev/null new-session -d -x 128 -y 20 -c "$root" \
  zsh -f "$root/run.zsh" 'docs/Two words.md'
# Glow adds two columns of its own inside the centered reading area.
wait_for_line ' {22}Short'
wait_for_line ' {22}one .* fourteen'
reader_tmux resize-window -x 60
wait_for_line '  one .* eleven'
reader_tmux resize-window -x 161
wait_for_line ' {38}one .* fourteen'
wait_for_line ' {38}Short'
if grep -q hidden "$root/screen"; then exit 1; fi

for directory in docs/ ''; do
  reader_tmux new-window -c "$root" zsh -f "$root/run.zsh" ${directory:+"$directory"}
  reader_tmux resize-window -x 128
  wait_for_line '.*Two words\.md'
  reader_tmux send-keys Enter
  wait_for_line ' {22}Short'
  reader_tmux send-keys q
done
