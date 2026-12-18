# Workarounds

The Nixpkgs sections record each deviation from a Nixpkgs package that works
around an upstream defect. Each entry says
which version the defect was observed in, when that was last confirmed, what
goes wrong, what we do instead, and what has to happen before the override is
deleted rather than carried.

The version recorded is **the packaged version that still has the defect**, not
the version we substitute — that one is in the code and changes when we change
it. The recorded version is a claim about someone else's release, so it is the
thing that goes stale on its own: once Nixpkgs moves past it, the entry needs
re-testing. [`tests/workarounds_test.sh`](../tests/workarounds_test.sh) checks
every recorded version against what the flake evaluates, so an update that
moves one of them fails and names the entry rather than leaving this file
quietly wrong; the check date says when a human last looked.

This is an index. The reasoning lives in a comment at the definition, where
someone reading the code meets it; what a comment cannot give is one place that
answers "what can we drop yet?".

Deliberately absent: overrides that encode our own integration rather than
someone else's defect — Obsidian's and Spotify's proxy flags, Rewaita's XDG
relocation patch — have no removal condition and stay as comments. Packages
taken from the unstable pin are policy, not deviation, and are argued in
[DECISIONS.md](DECISIONS.md#package-policy).

## Carried silently

Nothing announces the expiry of these. They keep building, and keep working,
long after the reason has gone; a stale version pin quietly holds the
environment *behind* the release pin, which is the package policy running
backwards. These are the entries worth re-reading on an update.

### gitleaks

- **Defect in:** `pkgs.gitleaks` at 8.30.1, on both pins.
- **Checked:** 2026-12-12 (stock 8.30.1 missed the GitHub token fixture,
  while pinned 8.18.4 detected it).
- **Upstream:** [gitleaks#2170](https://github.com/gitleaks/gitleaks/issues/2170),
  closed as completed on 2026-07-28, and
  [#2086](https://github.com/gitleaks/gitleaks/issues/2086) behind it. The fix
  is on master and unreleased: 8.30.1 (2026-03-21) is still the newest tag.
- **Defined in:** [flake.nix](../flake.nix).

8.30.1's default rules match nothing at all. A canonical GitHub PAT scans
clean — "no leaks found", exit 0 — where 8.18.4 flags the same token; AWS keys,
Slack tokens and SSH keys behave the same way, across every detection mode.
The release appears to have been cut from off-master code. A secret scanner
that silently passes everything is worse than no scanner, because it is trusted,
and this one gates the staged secret check on a repository intended to go
public.

We pin 8.18.4, the last release whose rules fire, and patch the version string
into the build. `doInstallCheck` is off because that release spells it
`gitleaks version` rather than `--version`, which is what Nixpkgs'
`versionCheckHook` expects.

**Removed when** gitleaks tags a release after 8.30.1 carrying the fix and
Nixpkgs picks it up. Bump the pin and confirm the canonical-token fixture in
[`tests/secret_scan_test.sh`](../tests/secret_scan_test.sh) still fails the
scan — that fixture exists for this bump.

### rewaita

- **Defect in:** `pkgs.rewaita` at 1.1.1, on both pins.
- **Checked:** 2026-09-20.
- **Upstream:** [SwordPuffin/Rewaita](https://github.com/SwordPuffin/Rewaita)
  released 1.1.7; nothing filed against Nixpkgs, which is simply behind.
- **Defined in:** [packages/rewaita.nix](../packages/rewaita.nix).

1.1.1 predates the CLI theme selector and the Firefox output that Rewaita's
current guide describes, and the theme core drives both: the generated palette
is selected non-interactively at activation, which 1.1.1 offers no way to do.

We override `src` to the 1.1.7 tag. The `postPatch` in the same file, which
moves Rewaita's mutable data under its own directory in `~/.local/share`, is
ours rather than a workaround and stays whatever Nixpkgs packages.

**Removed when** Nixpkgs carries 1.1.7 or later: drop `version` and `src`, keep
the `postPatch`.

### gnome-extension-manager

- **Defect in:** `pkgs.gnome-extension-manager` at 0.7.0, on the stable pin.
- **Checked:** 2026-12-12 (GIO reported no TLS backend with the stock wrapper
  and TLS support with the override).
- **Upstream:** a Nixpkgs packaging defect, not an
  [upstream](https://github.com/mjakeman/extension-manager) one. No issue or PR
  filed as of 2026-09-20 — worth filing, since the fix is one line.
- **Defined in:** [modules/desktops/gnome.nix](../modules/desktops/gnome.nix).

Nixpkgs builds it against libsoup3 but leaves `glib-networking` out of its
inputs, so `wrapGAppsHook4` writes a wrapper whose `GIO_EXTRA_MODULES` names
only dconf. GIO then has no TLS backend at all, falls back to
`GDummyTlsBackend`, and every request to extensions.gnome.org fails with "TLS
support is unavailable": the Browse tab is empty and nothing installs. NixOS
never sees this, because its GNOME module exports glib-networking's module
directory session-wide; `targets.genericLinux` has no equivalent, so on Fedora
the missing input is load-bearing rather than cosmetic.

We add `glib-networking` to `buildInputs`, which is enough — the hook picks it
up and prefixes the path itself.

**Removed when** Nixpkgs adds the input. Nothing will say so: an extra
`buildInput` stays harmless-looking forever, which is why this entry exists.

### nomacs

- **Defect in:** `pkgs.nomacs` at 3.23.3, using Qt 6.12.1 on the stable pin.
- **Checked:** 2026-12-12 (package and upstream review).
- **Upstream:** [nomacs#1715](https://github.com/nomacs/nomacs/issues/1715).
  The 26.11 package still needs a physical display check with both RHI
  variables unset.
- **Defined in:** [modules/programs/nomacs.nix](../modules/programs/nomacs.nix).

On 2026-10-21, nomacs 3.22.1 with Qt 6.11.2 stuttered on native Wayland when
switching images, zooming and panning in
frameless/fullscreen mode on the current host's 3200x2000, 200%-scaled display.
XWayland is smooth. A 720x720 JPEG also shows the problem, with image painting
taking about 2 ms; large-image decoding is not needed to reproduce it.

The launcher defaults `QT_WIDGETS_RHI=1` and `QT_WIDGETS_RHI_BACKEND=opengl`
for nomacs. Widget painting stays on the CPU, while composition/presentation
uses OpenGL/EGL instead of Wayland shared-memory buffers. The test window
reported `OpenGLSurface`, the Wayland trace showed GPU DMA-BUF buffers, and
the renderer was AMD Radeon 760M through radeonsi. The operator confirmed
smooth dragging and image switching. Real wheel input produced distinct zoom
levels, but zoom smoothness still needs normal-use confirmation. The desktop
entry and terminal command share this wrapper; Qt selects the session's native
backend.

The initial synthetic stress test was not a reliable backend comparison:
saturating the event loop also made XWayland slow. The real-pointer checks
used the operator's JPEG, the same fullscreen geometry and scale, and GNOME's
temporary input session. Neither the graphics session nor host configuration
was changed.

**Removed when** default native Wayland presentation, with both RHI variables
unset, is smooth during normal use on the current host after a Qt or nomacs
update. Remove the launcher wrapper and this entry together.

## Self-announcing

### Glow

- **Defect in:** `pkgs.glow` at 3.0.0, on the stable pin.
- **Checked:** 2026-12-19 in tmux with `glow -t -w 88 README.md`.
- **Upstream:** [Glow's document initialization](https://github.com/charmbracelet/glow/blob/v3.0.0/ui/ui.go#L149-L175)
  and [resize handler](https://github.com/charmbracelet/glow/blob/v3.0.0/ui/pager.go#L198-L201).
- **Defined in:** [Zsh](../modules/programs/zsh.nix) and the
  [reader patch](../packages/glow-reader.patch).

Opening a file directly renders it before the terminal size is known and
leaves the cached document empty. Resizing then clears the page. The `mdr`
build retains the original text and renders it on the first size event and
on subsequent resizes. It consistently hides front matter on each render.

**Removed when** stock Glow wraps directly opened files at startup and keeps
them visible through resizes. Retest with the
[reader test](../tests/glow_reader_test.sh) after dropping the caching changes.
Keep the centered viewport until upstream offers equivalent behavior.

## Neovim plugins

lazy.nvim pins these in
[configs/nvim/lazy-lock.json](../configs/nvim/lazy-lock.json), outside
Nixpkgs, so the version check does not read this section: the recorded commit
is compared against the lock by hand when a plugin update is taken.

### image.nvim

- **Defect in:** `3rd/image.nvim` at 365e2ac (2026-09-05), the locked commit.
- **Checked:** 2026-09-26.
- **Upstream:** [3rd/image.nvim](https://github.com/3rd/image.nvim); nothing
  filed.
- **Defined in:** [configs/nvim/lua/markdown_images.lua](../configs/nvim/lua/markdown_images.lua).

Markdown images switch between inline and cursor-only modes by calling
`image.setup()` again. The document integration attaches its text-change
watcher to a buffer only once, and that watcher keeps the options of the setup
that attached it. After a switch to cursor-only mode, any edit (`dd`, `gcc`,
undo) draws every image inline again.

We attach a second watcher after image.nvim's. It replaces the render that
image.nvim just queued, through image.nvim's internal render scheduler, with
one that re-enters the current setup's `BufEnter` autocmd. It goes through the
scheduler because undo and redo block autocmds.
[`tests/nvim_markdown_images_test.lua`](../tests/nvim_markdown_images_test.lua)
reproduces the defect against the real integration.

**Current status:** The workaround restores correct rendering, but image
previews are very laggy in normal use. `image.nvim` is temporarily disabled in
its plugin spec until that performance problem is addressed.

**Removed when** image.nvim's watcher reads the current options, or a mode
switch no longer needs a second `setup()`. The workaround relies on an internal
module and scheduler key names, so a plugin update that renames them makes the
test fail rather than the editor.

## Fedora host workarounds

### Xerox WorkCentre 3025 over USB

Checked on Fedora 44 on 2026-11-22. Fedora's system CUPS and udev own this
setup. Set it up manually on hosts that use this printer.

**Printing.** Fedora ships `splix` 2.0.1-6.fc44. Upstream added the 3025 in
2.0.2. CUPS reported completed jobs with the WorkCentre 7345 Gutenprint
driver, but no page came out. The `WorkCentre-3025-SpliX` USB queue uses the
3025 PPD and the filter installed by the locally built Fedora RPM
`splix-2.0.2-0.1.local.fc44.x86_64`. Install the saved binary RPM with
`sudo dnf install ./splix-2.0.2-0.1.local.fc44.x86_64.rpm`. Keep the source
RPM with it for rebuilding. When adding a queue, select the WorkCentre 3025
driver shown by `lpinfo -m` as `drv:///splix/splix-xerox.drv/wc3025.ppd`.
Its display name still says `2.0.0` because that is the upstream PPD label.
CUPS saves the queue and PPD under `/etc/cups/`. The operator confirmed a
physical page printed after installing the RPM.
[Fedora package](https://packages.fedoraproject.org/pkgs/splix/splix/fedora-44.html) ·
[SpliX 2.0.2 release notes](https://github.com/OpenPrinting/splix/releases/tag/2.0.2)

**Remove the print workaround when** Fedora ships `splix` 2.0.2 or later
with the 3025 entry. Upgrade with DNF, confirm ownership with
`rpm -qf /usr/lib/cups/filter/rastertoqpdl`, and print a test page with
`lp -d WorkCentre-3025-SpliX /usr/share/cups/data/default-testpage.pdf`.

**Scanning.** With `sane-backends` 1.4.0-6.fc44, the `xerox_mfp` backend
recognized the scanner as root, but Fedora's scanner hardware database
omitted USB ID `0924:42da`. The host's `/etc/sane.d/xerox_mfp.conf` includes
`usb 0x0924 0x42da`. Put this rule in
`/etc/udev/rules.d/69-xerox-3025.rules` to grant access to the active local
session.

```udev
SUBSYSTEM=="usb", ENV{DEVTYPE}=="usb_device", ATTR{idVendor}=="0924", ATTR{idProduct}=="42da", TAG+="uaccess"
```

Run `sudo udevadm control --reload-rules`, reconnect USB, and check
`scanimage -L` from the desktop session without `sudo`. The operator
confirmed that the Xerox appeared after reconnecting.

**Remove the scan workaround when** Fedora's scanner rules grant access to
`0924:42da`. Remove the local rule, reload the rules, reconnect USB, and
verify discovery and a scan in Document Scanner.

## Removed

- **mpvScripts.thumbfast:** source override removed on 2026-12-12. Nixpkgs
  26.11 packages the identical commit, `0f711de`, with the Linux thumbnailer
  environment fix.
- **python3Packages.spotapi:** proxy fallback removed on 2026-11-09 after
  confirming that unpatched 1.2.8 honors `HTTPS_PROXY` and `https_proxy` through
  [curl_cffi](https://github.com/Aran404/SpotAPI/commit/369bbc691f6492d57fbbd5b6dd85d12163e6fd8c).
  A local CONNECT proxy check also confirmed explicit proxy arguments take
  precedence; `modules/scripts.nix` now uses plain `unstablePkgs.spotdl`.
