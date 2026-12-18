#!/usr/bin/env bash
# Exercise the built service on a private bus without opening a terminal.
set -euo pipefail
repo=$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")/.." && pwd)
service=$(nix build --no-link --print-out-paths \
  "$repo"'#homeConfigurations.z.config.xdg.dataFile."dbus-1/services/org.gnome.Ptyxis.service".source')
console=$(sed -n 's/^Exec=//p' "$service")
root=$(mktemp -d)
trap 'rm -rf -- "$root"' EXIT

mkdir "$root/Two words"
mkfifo "$root/args"
cat > "$root/wezterm" <<'EOF'
#!/bin/bash
printf '%s\n' "$@" > "$HOME/args"
EOF
chmod +x "$root/wezterm"

HOME=$root dbus-run-session -- bash -euo pipefail -s "$console" <<'EOF'
# Hide systemd-run so the service uses its direct launch fallback.
PATH=$HOME WEZTERM_CONSOLE_WEZTERM="$HOME/wezterm" "$1" &
pid=$!
trap 'kill "$pid"' EXIT
gdbus wait --session --timeout 5 org.gnome.Ptyxis
call() {
  gdbus call --session --dest org.gnome.Ptyxis --object-path /org/gnome/Ptyxis \
    --method "org.freedesktop.Application.$1" "${@:2}" >/dev/null
  timeout 5 cat "$HOME/args"
}
call Open "['file://$HOME/Two%20words']" '{}' |
  diff -u <(printf '%s\n' start --new-tab --cwd "$HOME/Two words") -
call Activate '{}' | diff -u <(printf '%s\n' start --cwd "$HOME") -
EOF
