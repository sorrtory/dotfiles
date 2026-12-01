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
- **Checked:** 2026-09-20.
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

### mpvScripts.thumbfast

- **Defect in:** `pkgs.mpvScripts.thumbfast` at 0-unstable-2025-02-04, on the
  stable pin. Unstable already carries 0-unstable-2026-06-28.
- **Checked:** 2026-09-20.
- **Upstream:** [po5/thumbfast](https://github.com/po5/thumbfast); fixed
  upstream and in Nixpkgs unstable, so only the release pin is behind.
- **Defined in:** [modules/programs/mpv.nix](../modules/programs/mpv.nix).

The packaged commit spawns the thumbnailer with `env = "PATH=..."`, which
discards every other variable — including the Wayland and X11 ones the
subprocess needs to open a display. Thumbnails never appear on Linux. Upstream
has since restricted that stripping to darwin.

We pin commit `0f711de`, the commit after the packaged one. The legacy checkout
was already on it, so taking the Nixpkgs pin unchanged would have been a
regression rather than a neutral move.

**Removed when** the stable pin reaches `0-unstable-2026-06-28` or later. This
is the closest to expiry of anything in this file.

### gnome-extension-manager

- **Defect in:** `pkgs.gnome-extension-manager` at 0.6.5, on both pins.
- **Checked:** 2026-09-20.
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

### sublime4

- **Defect in:** `pkgs.sublime4` at 4200, on both pins.
- **Checked:** 2026-09-20.
- **Upstream:** no issue; this is an end-of-life runtime in a vendor binary,
  resolved by Sublime shipping build 4205 or later.
- **Defined in:**
  [modules/programs/sublime-text.nix](../modules/programs/sublime-text.nix).

Both plugin hosts of build 4200, the Python 3.3 and 3.8 ones, link OpenSSL 1.1.
Nixpkgs marks `openssl_1_1` insecure and Hydra builds no insecure package, so
the permitted-insecure exception this needed compiled OpenSSL 1.1 from source
on every pin bump. Neither alternative works: no target distro ships OpenSSL
1.1 for the binary's rpath to find, and the unstable package drops it by
deleting the 3.3 host, a build Nixpkgs marks broken and which leaves the 3.8
host unable to load its libraries, so no plugin runs at all.

We link the `libssl.so.1.1` and `libcrypto.so.1.1` that Sublime's own tarball
already ships — the same end-of-life runtime the official build runs, one patch
release older at 1.1.1v — so the exposure is unchanged and Nix stops flagging
it. That copy's compiled-in certificate directory is a sublimehq build prefix
that exists on no machine, so the wrapper sets `SSL_CERT_FILE` to the Nixpkgs
CA bundle unless the environment already names one.

**Removed when** the stable pin is build 4205 or later, whose plugin host links
OpenSSL 3: delete the vendored derivation and the `SSL_CERT_FILE` wrapper
together. Half-announcing — if Nixpkgs drops the `openssl_1_1` argument,
`.override` throws; if it only bumps the build, nothing does.

### nomacs

- **Defect in:** `pkgs.nomacs` at 3.22.1, using Qt 6.11.2 on the stable pin.
- **Checked:** 2026-10-21 (current-host drag checks and operator review).
- **Upstream:** no matching issue identified or filed. The exact defect in
  the Qt/Mutter presentation path has not been isolated; Qt's
  [RHI implementation](https://github.com/qt/qtbase/blob/v6.11.2/src/gui/painting/qbackingstorerhisupport.cpp#L257)
  provides the alternative used here.
- **Defined in:** [modules/programs/nomacs.nix](../modules/programs/nomacs.nix).

Native Wayland stutters when switching images, zooming and panning in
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

These patch a named line of someone else's source through `--replace-fail` or
assert that the original text is present, so the build breaks the moment
upstream touches it. They still need an entry to say what to do when that
break arrives, but they will not rot unnoticed.

### vscode

- **Defect in:** `pkgs.vscode` at 1.144.0, on the stable pin.
- **Checked:** 2026-11-09.
- **Upstream:** [Nixpkgs#585147](https://github.com/NixOS/nixpkgs/pull/585147)
  proposes the stable backport; it is still open and unmerged as of the check
  date. The locked unstable pin's
  [generic builder](https://github.com/NixOS/nixpkgs/blob/1d060086d60cb76a40cf37109f979d88a5bd6396/pkgs/applications/editors/vscode/generic.nix#L448-L489)
  already handles the new layout.
- **Defined in:** [modules/programs/vscode.nix](../modules/programs/vscode.nix).

The stable pin updates VS Code to 1.144.0 but its builder still removes
`@vscode/ripgrep/bin/rg`. The archive instead ships
`@vscode/ripgrep-universal/bin/linux-x64/rg`, so `patchPhase` fails before the
user environment can build.

We replace the old path in the package's `postPatch` with the new Linux x64
path, preserving the replacement with Nixpkgs' ripgrep and the rest of the
stable package. The override applies only to 1.144.0. The 1.119.0
archive still contains the original path. An assertion makes a changed
builder for 1.144.0 require review.

**Removed when** the stable builder handles `ripgrep-universal` itself: delete
the override and this entry together, then build the activation package.

### gnomeExtensions.blur-my-shell

- **Defect in:** `pkgs.gnomeExtensions.blur-my-shell` at 72, on both pins.
- **Checked:** 2026-09-20.
- **Upstream:** [blur-my-shell#866](https://github.com/aunetx/blur-my-shell/issues/866),
  fixed by [#867](https://github.com/aunetx/blur-my-shell/pull/867), merged
  2026-04-29. v72 was published 2026-04-09 and there is no v73, so the fix is
  in no release.
- **Defined in:** [modules/desktops/gnome.nix](../modules/desktops/gnome.nix).

With application blur on and GNOME's `workspaces-only-on-primary` set, the
secondary monitor's windows disappear after a workspace switch. The extension
patches `_finishWorkspaceSwitch` to hide every window of every inactive
workspace, and a window on the secondary monitor counts as being on all
workspaces, so hiding it for one inactive workspace hides it everywhere. The
windows keep working and still appear in the overview and Alt+Tab; nothing is
drawn.

Nixpkgs fetches this from the published zip on extensions.gnome.org rather than
from git, so neither pin can carry the fix before upstream tags a release — the
unstable pin is no help here.

We apply the upstream hunk to `components/overview.js`, skipping windows for
which `is_on_all_workspaces()` holds.

**Removed when** the packaged version rises above 72. `--replace-fail` breaks
the build at that point rather than leaving a patch that silently matches
nothing.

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

- **python3Packages.spotapi:** proxy fallback removed on 2026-11-09 after
  confirming that unpatched 1.2.8 honors `HTTPS_PROXY` and `https_proxy` through
  [curl_cffi](https://github.com/Aran404/SpotAPI/commit/369bbc691f6492d57fbbd5b6dd85d12163e6fd8c).
  A local CONNECT proxy check also confirmed explicit proxy arguments take
  precedence; `modules/scripts.nix` now uses plain `unstablePkgs.spotdl`.
