# Dotfiles

A cross-distribution Linux user environment built with Nix flakes, Home Manager,
and sops-nix. The host distribution keeps hardware and system integration; this
repository owns the packages, programs, shell, and reproducible secrets of one
user account.

The main machine runs Fedora with this environment installed and in daily use.
The repository stays cross-distribution: the bootstrap supports Debian/Ubuntu,
Fedora and Arch. Feature migration from legacy configuration is still in
progress; active work is tracked in [`.scratch/`](.scratch/), and
[staging evidence](docs/STAGING.md) records what ran on fresh machines. The
current profile targets user `z` on `x86_64-linux`.

The installed selectable VPN is described in
[the operator guide](docs/VPN.md) and
[the decision log](docs/DECISIONS.md#scripts-and-privileged-networking). The
encrypted inventory supplies this machine's WireGuard peer and shared routes;
encrypted hostname policy selects the default and installed-application pins.

## Install on a fresh machine

Before activation, the encrypted VPN policy must contain the machine's
hostname and assign it its own WireGuard peer from the encrypted inventory.
Never run two machines or clients with the same peer at once. The staging VM
runs alongside the main machine with hostname `fedora-staging`, which has a
separate peer. It can use the `staging` Home Manager output name for bootstrap
compatibility: start with `DOTFILES_HOME_CONFIGURATION=staging`. The selected
output name is remembered by later `home-manager` phase runs; the hostname
policy, rather than that output name, selects the peer.

```bash
git clone https://github.com/sorrtory/dotfiles.git ~/Documents/dotfiles
cd ~/Documents/dotfiles
./scripts/bootstrap.sh install
```

That runs every phase below in order and skips the ones already satisfied. Most
phases run unattended; the table says where one stops to ask you for something:

| #   | Phase             | What it does                                                                                                                                                                 | What it asks you for                                                     |
| --- | ----------------- | ---------------------------------------------------------------------------------------------------------------------------------------------------------------------------- | ------------------------------------------------------------------------ |
| 01  | `host-repos`      | On Fedora, pins the base, updates and RPM Fusion repositories to Yandex mirrors, disables the unreachable Cisco OpenH264 repository, and reconciles the package set, so every later phase resolves from known endpoints. Does nothing elsewhere. | sudo password |
| 02  | `host-deps`       | Installs the host commands later phases need, using the distro package manager, and refreshes `ca-certificates` until a CA bundle sits where Nix looks for one. The [script itself](scripts/bootstrap/02-host-deps.sh) is the authoritative dependency list. | sudo password                                                            |
| 03  | `nix`             | Installs official multi-user Nix and enables `nix-command` and flakes.                                                                                                       | sudo password                                                            |
| 04  | `secret-recovery` | Takes `gh`, `keepassxc-cli`, and `age` from this flake, then restores the age identity to `~/.config/sops/age/keys.txt`.                                                     | **GitHub sign-in** on any device, then your **KeePassXC vault password** |
| 05  | `home-manager`    | Builds and activates the user environment: packages, program modules, and configs. Never uses privilege.                                                                     | —                                                                        |
| 06  | `yt-dlp`          | Installs the verified official release binary into `~/.local/bin`, so `yt-dlp -U` stays your update path.                                                                    | —                                                                        |
| 07  | `docker`          | The deliberate privileged exception: installs Docker's host components and adds you to the `docker` group.                                                                   | sudo password                                                            |
| 08  | `login-shell`     | Makes the distro-provided Zsh your login shell.                                                                                                                              | sudo password                                                            |
| 09  | `user-linger`     | Keeps user services, including the local proxy, running before login and after logout.                                                                                       | Host polkit authentication, if required                                  |
| 10  | `apparmor`        | On Ubuntu's restricted user namespaces, installs the exact-path allowances Vesktop, `vpn`, VS Code and Obsidian need, generated by phase 05. Does nothing elsewhere.         | sudo password                                                            |
| 11  | `virtualization`  | Installs distro QEMU/KVM, libvirt, virt-manager, virt-install and UEFI firmware; enables local services and the default VM network, and binds its bridge to the firewalld `libvirt` zone so guests can reach DHCP. | sudo password |
| 12  | `fedora-amd-gpu`  | On Fedora with an AMD GPU, installs the Mesa VA-API freeworld driver, AMD firmware/kernel packages and GStreamer codecs. Does nothing elsewhere. | sudo password |
| 13  | `native-toolchain` | Installs the host Clang, GTK 3 development files and `pkg-config` that native desktop builds link against, then proves them by compiling a GTK program with no Nix in the result. | sudo password |
| 14  | `nix-gpu`         | Points `/run/opengl-driver` at the Nixpkgs GPU drivers from phase 05 and installs the boot rule that recreates it, so Nix programs such as WezTerm can open a window. Rerun after a `flake.lock` bump moves the drivers. | sudo password |
| 15  | `nvim-plugins`    | Drives lazy.nvim, mason and nvim-treesitter once, in advance: the pinned plugin tree, language servers, formatters and parsers named by the editor's own specs. Roughly a gigabyte that would otherwise arrive during your first edit on a new machine. | — |

**Then open a new login session.** The new shell, `PATH`, and Docker group
membership only take effect there, as does any newly added libvirt membership.

### Virtual machines

The `virtualization` bootstrap phase supports systemd-based x86_64
Debian/Ubuntu, Fedora and Arch hosts:

```bash
./scripts/bootstrap.sh install virtualization
./scripts/bootstrap.sh status virtualization
virt-manager --connect qemu:///system
```

KVM is supplied by the host kernel. QEMU, libvirt, virt-manager, virt-install and UEFI
firmware all come from the distro so its services, drivers and security policy
stay together. Home Manager does not install a second virtualization stack.
The phase is also part of the full bootstrap run. On NixOS, configure
virtualization through the host NixOS configuration instead.

Installation preserves an existing libvirt daemon layout, enables its local
Unix sockets and boot services, and starts the `default` network with autostart.
An existing network definition is reused; a missing one uses the distro's XML.
If its subnet conflicts with a host network, adjust the network in virt-manager
and retry. This is common with nested VMs and Fedora does not resolve it for
you: a guest on the outer host's `192.168.122.0/24` fails with
`Network is already in use by interface enp1s0`, and
[docs/STAGING.md](docs/STAGING.md#bootstrap-progress) has the commands. The phase does not rewrite networks,
VM definitions or storage pools, and it has no uninstall action that could
remove VM data.

Where firewalld runs and defines a `libvirt` zone, the phase records the
network's bridge in that zone permanently. libvirt binds the bridge itself when
it starts the network, but only in the running firewall: on a parallel boot
firewalld can initialise its zones afterwards and drop the binding, and a later
`firewall-cmd --reload` drops it again. The bridge then falls through to the
default zone, which does not open port 67, so guests come up with an IPv6
link-local address, no IPv4 lease and no route off the host — while libvirt
still reports the network active. A permanent binding is reapplied by firewalld
on every start and reload. Hosts running ufw, nftables alone or no firewall are
left untouched.

Where the distro provides a `libvirt` group, the phase adds the invoking user.
System libvirt access permits privileged VM management; authorization otherwise
uses the distro's polkit policy and may prompt in the desktop session.
Status checks packages, services, the network and its firewall zone without
sudo. It warns when
`/dev/kvm` is absent; enable hardware virtualization in firmware, or nested
virtualization in the outer host. Confirm acceleration with
`virt-host-validate qemu` and by starting a VM after login.

Upstream documents [distro installation](https://virt-manager.org/download.html)
and [libvirt service layouts](https://libvirt.org/daemons.html). Package choices
follow [Ubuntu](https://ubuntu.com/server/docs/how-to/virtualisation/libvirt/),
[Fedora](https://packages.fedoraproject.org/pkgs/libvirt/) and
[Arch](https://wiki.archlinux.org/title/Libvirt).

Verified in 2026 on an Ubuntu 24.04 staging VM: installation, unprivileged
status, repeat-run skipping, and starting a transient, diskless KVM guest
attached to the default network. That proves guest startup with hardware
acceleration on Ubuntu; it does not test a guest OS, guest internet access, or
the virt-manager GUI, and it is not evidence about any other distribution.
Debian, Fedora, Arch and the modular daemon layout have automated command-flow
tests; they still need real-machine verification. See the
[staging verification record](docs/STAGING.md#historical-ubuntu-verification).

`vm-create NAME` provisions a fresh Ubuntu 24.04 cloud server with 2 CPUs,
2048 MiB RAM and an independent 20 GiB disk:

```bash
vm-create dev-server
vm-create larger-server --cpus 4 --ram 4096 --disk 40G --upgrade --autostart
vm-create interactive-server --ssh
vm-create desktop-test --desktop --view
```

Run it as your ordinary user. It needs the host virtualization stack, the active
`default` IPv4 NAT network, and an active directory storage pool named `default`
(normally `/var/lib/libvirt/images`). Create a missing pool in virt-manager, or
select an existing one with `--pool`. The command delegates volume creation,
upload, cloning and resizing to libvirt rather than invoking sudo.

The guest user defaults to your host username and has passwordless sudo. Your
`~/.ssh/id_ed25519_servers.pub` keys are installed for that user and root;
passwords are locked and incoming SSH is allowed only from the NAT gateway,
which is the host. The private SOPS identity stays on the host and is used to
verify SSH access. An encrypted identity must already be unlocked in ssh-agent.
`--ssh-key FILE` and `--identity FILE` select another matching pair.

`--desktop` installs Ubuntu GNOME with automatic login for the guest user and
defaults to 4 CPUs, 4096 MiB RAM and a 40 GiB disk. Explicit resource settings
override those defaults. Passwords stay locked; idle screen locking and
suspension are disabled, and welcome and automatic GUI upgrade prompts are
skipped. The
SPICE console uses the local libvirt connection without a listening network
port. `--view` implies desktop mode and opens the console after verification,
using the host's `virt-viewer` or falling back to `virt-manager`. It needs a
graphical host session; `--desktop` alone also works from SSH and prints the
viewer command for later.

First boot installs OpenSSH, the QEMU guest agent, curl, wget, git, vim, htop and
UFW. Full package upgrades, VM autostart and an interactive SSH session are
opt-in. Creation completes cloud-init, shuts down and starts the guest once to
finish virt-install's temporary first-boot lifecycle, then verifies SSH, sudo,
services, locked passwords, firewall rules and guest-agent communication. Desktop
mode also waits for an active, unlocked GNOME session and checks its idle settings.
`--timeout SECONDS` changes the readiness deadline: 30 minutes for servers and
60 minutes for desktops. `vm-create --help` lists all settings and usage examples. Image
downloads show a progress bar, and successful creation prints copyable user
and root SSH commands.

The verified Ubuntu release is cached under `${XDG_CACHE_HOME:-~/.cache}/vm-create`
and as a checksum-named base volume in the selected pool. Downloads use an
immutable release URL and resume safely; `--refresh-image` selects the latest
released Ubuntu 24.04 build. Each guest gets an independent disk, so retiring a
cached base does not break its VMs. Existing names and disks are refused. A
failure before domain creation removes the newly created guest disk; a defined
VM whose first boot fails is kept for inspection. The command never repairs or
deletes an existing VM.

The source can also run before Home Manager activation:
`./scripts/bin/vm-create.sh NAME`. [Public-interface tests](tests/vm_create_test.sh)
exercise settings, keys, cache reuse, interrupted downloads and failure cleanup
without creating a real VM. The [live reboot test](tests/manual/vm-create.sh)
checks a disposable guest through libvirt and SSH.

### Local proxy

The sing-box user service exposes SOCKS5/HTTP at `127.0.0.1:1080` and HTTP at
`127.0.0.1:3128`. Applications opt in through their proxy settings, or use
`proxy-on` / `proxy-off` in one shell. To resolve names through the proxy with
curl, use `curl --proxy socks5h://127.0.0.1:1080 https://api.ipify.org`.
The shell helper's `socks5://` setting does not itself guarantee remote DNS.
The `claude` and `codex` launchers always use the HTTP listener independently
of the current shell's proxy settings, because neither program has a proxy
option of its own to pass.

The downloaders do have one, so they are not wrapped. `$PROXY` holds the HTTP
listener's address, and the `download` command translates it into whichever
spelling its backend uses. See [Downloading and converting](#downloading-and-converting).

Use `systemctl --user status sing-box` to inspect the backend. The encrypted
inventory and hostname policy select which routes this machine may use. Run
`vpn-egress list` to see them, `vpn-egress status` to read the active and
declarative defaults, `vpn-egress use NAME` to select a temporary default, and
`vpn-egress default` to restore the declarative one. `vpn-egress check NAME`
tests a named route through the backend. The local proxy, plain `vpn` command
and whole-host TUN follow the active default. Installed-app pins and
`vpn --egress NAME -- PROGRAM` stay on their named routes when it changes.

`vpn-up` explicitly starts a supervised, credential-free whole-host TUN using
the same user backend; `vpn-down` stops it and restores ordinary host routing.
The backend keeps its own credentials, so this does not start or hand over a
second WireGuard client. These commands need sudo at runtime; Home Manager
activation does not. While the TUN is active, public IPv4 and host DNS follow
the selected default. A failed selected route blocks that traffic instead of
falling back to the physical connection. LAN and link-local routes remain on
the physical interface. The default routes are currently IPv4-only.

`vpn PROGRAM [ARGUMENT...]` runs one program with all of its traffic, UDP and
DNS included, inside a namespace that reaches the network only through this
backend. Its capture works whether the whole-host TUN is up or down; a failed
backend or selected route blocks its traffic rather than going direct.
Electron and Chromium apps other than Vesktop are not supported yet.

Vesktop and AyuGram are installed this way: each one's command, menu entry
and deep-link handler (`discord://`, `tg://`) always start it through the
VPN, and a copy already running outside the VPN is refused rather than
silently reused. Vesktop's preferences live in `configs/vesktop/settings.json`,
which Vesktop edits in place, and its colors come from the palette like every
other themed app ([Themes](#themes)). AyuGram keeps its own settings but takes
its colors from the palette too. Vesktop's Electron needs phase 10 on Ubuntu; see
[docs/VESKTOP-APPARMOR.md](docs/VESKTOP-APPARMOR.md). AyuGram is a native Qt
binary and needs no such allowance.

VS Code and Obsidian need only TCP, so they use the HTTP proxy at
`127.0.0.1:3128` instead of the VPN: VS Code through `http.proxy` in its
settings, Obsidian through a `--proxy-server` flag. Their Electron sandbox
still needs phase 10 on Ubuntu, or they abort at startup.

### Downloading and converting

Two commands. `download` fetches, `convert-to` works on files already on disk.

```bash
download 'https://youtu.be/...'                  # video via yt-dlp
download 'https://soundcloud.com/artist/track'  # audio via yt-dlp
download 'https://artist.bandcamp.com/album/...' # audio via yt-dlp
download 'https://www.pinterest.com/pin/...'    # original media via gallery-dl
download 'https://drive.google.com/file/d/...'  # file via gdown
download 'https://disk.yandex.ru/d/...'         # file via aria2c
download --as mp3 'https://youtu.be/...'        # extracted and encoded
download --as mp3 'https://youtu.be/...' -- --no-embed-thumbnail # skip artwork
download --as jpg 'https://www.pinterest.com/pin/...' # still images re-encoded
download --using gallery-dl 'https://example.org/post/...' # override the guess
download --as mp4 URL -- --playlist-items 1-3   # yt-dlp option after --

convert-to mp3 *.m4a
convert-to mp4 clip.mkv        # remux if the codecs fit, else transcode
convert-to mp4 song.mp3        # cover art plus audio, as a still video
convert-to mp3 *.flac --cover folder.jpg   # embed a picture; mp3 audio is copied
convert-to mp3 -R song.mp3 --cover art.jpg # the same, in place
convert-to gif clip.mp4        # two-pass palette, 15 fps, 480px wide
convert-to jpg *.png *.webp    # still images through ImageMagick
```

The URL chooses the backend and its normal result. `--as` asks that backend for
another result; `--using` overrides the backend. YouTube, Vimeo, TikTok and Twitch default to video, SoundCloud and Bandcamp to audio,
Spotify to MP3, and Pinterest, Instagram, Imgur, Pixiv, ArtStation,
DeviantArt, Flickr, e621 and Danbooru to gallery-dl's published media. Google Drive uses gdown;
ordinary direct file URLs use aria2c. For an unknown site, `download` offers an
interactive backend picker. Scripts must specify `--using` instead.

yt-dlp audio results embed the source's artwork by default, for SoundCloud,
Bandcamp, YouTube and other yt-dlp sources. WAV and raw AAC cannot carry
artwork through yt-dlp, so `--as wav` and `--as aac` skip it. Add
`-- --no-embed-thumbnail` to leave artwork out of any other audio result.

Backend options go after `--`, untouched. `--cookies FILE` and
`--cookies-from-browser BROWSER` work before the URL and are translated for the
chosen backend. Cookies are off by default; retry with `download -f URL`
(`--firefox`) to use Firefox cookies. Files land directly in the current directory;
gallery-dl's site and album subfolders are disabled by default. Use the backend's
own destination option (`-P` for yt-dlp, `-D` for gallery-dl, `-d` for aria2c,
`-O` for gdown). `PROXY= download URL` runs direct. `--spotify-meta` sends a
YouTube link to spotdl for Spotify tags. Multiple URLs must use the same
backend and default result; gdown takes one URL per invocation.
With gdown, `--cookies-from-browser` copies the Google session into
`~/.cache/gdown/cookies.txt`; treat that file as a login credential.

Public Yandex.Disk links are resolved through the Disk API before aria2c
receives the temporary file URL. The API request follows `PROXY` as well.
Yandex may refuse downloads when the owner disabled them or the public link
reached its download limit.

`download --as jpg` and `download --as png` remove each original they converted, and only
after the new file exists and is not empty; videos and animations are left
alone. `download --as png` skips JPEG sources, because re-encoding a lossy image
into a lossless container only makes it bigger. `convert-to` never removes
anything unless asked with `-R`/`--replace`, and refuses the whole batch before
encoding if an output already exists — `--force` overrides. With `-R` the
output takes the input's place: `convert-to mp3 -R song.mp3 --cover art.jpg`
rewrites `song.mp3`, and `convert-to mp3 -R *.flac` deletes each flac once its
mp3 is written and non-empty.

`gif` is deliberately a `convert-to` target only: a one-pass GIF bands visibly,
so download the clip first.

### Website mirrors

`mirror-website` saves linked pages and assets as ordinary files, rewriting
downloaded links for offline browsing:

```bash
mirror-website https://example.com/
mirror-website --domains cdn.example.net https://example.com/
mirror-website --to ./reading --page https://example.com/article
mirror-website --depth 2 https://example.com/ -- --wait=0
mirror-website https://example.com/section/ -- --no-parent
```

Files land under `./mirror/<host>/` by default; open a saved `index.html`.
The default crawl is recursive with unlimited link depth, staying on the
starting host. Recursion and host scope are separate: it follows discovered
links repeatedly, but only within that host. For a seed on `example.com`:

| Discovered content | Default behavior |
| --- | --- |
| Linked page on `example.com` | Download it and follow its links |
| Asset on `example.com` | Download it |
| Page or asset on `cdn.example.com` or another host | Skip it |
| Page excluded by robots rules | Download it if discovered |

Subdomains are different hosts. To include the site's subdomains and an
external asset domain, use:

```bash
mirror-website --domains example.com,cdn.example.net https://example.com/
```

`--domains` adds domains and their subdomains for both pages and assets;
it automatically retains the starting host. This permits recursive page
crawling on the added domains too, rather than limiting them to assets.
Unrestricted `--span-hosts` after `--` can crawl far beyond the original site.

`--page` saves only the given page but allows its discoverable assets from
any host. `--depth N` limits link depth; `0` means unlimited. Starting at the
site's root helps discover its linked pages. A deeper seed can still lead
elsewhere on the same host; append `-- --no-parent` to stay below its directory.
Wget options after `--` override defaults, and `--dry-run` prints the command
without downloading.

Re-running updates the same mirror using server timestamps and keeps files
that disappeared online. TLS verification stays enabled. Robots rules are
ignored by default; append `-- -e robots=on` to respect them for a run.
Like `download`, it uses `$PROXY`; `PROXY= mirror-website URL` runs direct.
The mirror can miss external assets outside the allowed hosts, pages with
no discoverable links, and links or content generated by JavaScript. Wget
does not execute JavaScript or guarantee complete streaming media. Links
that weren't downloaded still lead online; recursive crawling does not
guarantee a complete copy of the website.

Downloads are sequential. The defaults `--wait=1 --random-wait` pause roughly
0.5–1.5 seconds between retrievals, plus download time. For a large crawl or
a small site, use a wait of three to five seconds:

```bash
mirror-website https://example.com/ -- --wait=3
mirror-website https://example.com/ -- --wait=3 --limit-rate=2m
```

`--wait=3` retains random waiting, giving roughly 1.5–4.5 seconds between
retrievals. `--limit-rate=2m` caps download bandwidth at approximately 2 MiB/s;
it does not replace request pacing. `--wait=0` removes the delay.

HTTP 429 (Too Many Requests) is not automatically retried. If it appears,
stop the crawl and rerun with a longer wait after the server's requested
cooldown. `--waitretry` raises the ceiling of linear retry backoff, rather
than setting a long initial delay. Each URL has at most three attempts.
See the [Wget download options](https://www.gnu.org/software/wget/manual/wget.html#Download-Options).

### GNOME application shortcuts

Application shortcuts use Run or Raise: focus an existing matching window,
restore it if minimized, and switch to its workspace. If no window matches,
launch the app. With several matching windows, the first press selects the
most recently used one; pressing again while one is focused cycles through
the others. A single matching window stays focused.

This covers `Ctrl+Alt+T` (WezTerm), `Super+F` (Firefox), `Super+E` (Files),
`Super+C` (Code), `Super+T` (Sublime), `Super+S` (Spotify), and `Super+M`
(AyuGram). `Super+K` selects the Knowledge-Database Obsidian vault and
`Super+N` selects private Notes and always runs `vault notes` to check that the
vault is unlocked and open its private Obsidian profile. `Shift+F11` always
starts an interactive screenshot.

After activating this change, log out and back in so GNOME discovers the
extension and releases the old launcher bindings. The bindings and window
matches live in [the GNOME module](modules/desktops/gnome.nix), which generates
`~/.config/run-or-raise/shortcuts.conf`. Later shortcut edits need an extension
reload after activation, or another login:

```bash
gnome-extensions disable run-or-raise@edvard.cz
gnome-extensions enable run-or-raise@edvard.cz
```

Nautilus's “Open in Console” (`Ctrl+.`, or `E` in the context menu) opens
WezTerm. Nautilus hard-codes Ptyxis's D-Bus name for that action, so the
WezTerm module installs a user D-Bus service that answers to that name and
starts WezTerm in the folder. Launching Ptyxis from the app grid opens WezTerm
too. To get the real Ptyxis back, remove
`~/.local/share/dbus-1/services/org.gnome.Ptyxis.service` and sign in again.

Obsidian matching uses its standard vault-name suffix in the window title.
Renaming a vault or changing that title with a plugin requires updating its
match. Additional vaults also named `Notes` are indistinguishable by title.

`vault notes [PATH]` creates `Notes/` and `.obsidian-profile/` inside the
unlocked private vault on first use. The second directory holds Obsidian's
vault registration and application state, so the ordinary Obsidian vault list
does not need to know about private Notes. Both directories are encrypted when
locked. The app profile is machine-local; do not sync it between active
machines. Existing note files and their `.obsidian` settings stay in `Notes/`.

Close the private Notes window before `vault lock`. A running private instance
blocks a normal lock; confirming Force also stops that instance before
unmounting. The knowledge database stays open. If Notes was previously added
to the ordinary Obsidian profile, close its old window and use **Manage Vaults
→ Remove from list** there once. The command does not rewrite the ordinary
profile or erase its historical caches.

### Themes

Two settings in `home.nix` choose the look of every themed app:
`dotfiles.theme.name` — `gruvbox`, `autumn-leaves` or `onedark`, one palette
file each under `modules/theme/palettes/` — and `dotfiles.theme.transparency`.
A switch is a Nix change, not a runtime command: edit either and re-activate.

```bash
./scripts/bootstrap.sh install home-manager
# or, to drive Home Manager directly:
home-manager switch --flake ~/Documents/dotfiles#z
```

Bare `home-manager switch` looks for a channel configuration under
`~/.config/home-manager`, which this repository deliberately does not have.

| App | Takes a switch |
|---|---|
| WezTerm, Zsh, Sublime Text, Terminus, Vesktop | live: they watch their file |
| GNOME Shell, GTK, Firefox | live, through Rewaita; a GTK program reads its colors at startup, so open windows keep theirs |
| Firefox internal pages and palette | full Firefox restart |
| Wallpaper, accent, icons | live, through dconf |
| Neovim, Spotify, Obsidian, Telegram | next start |
| VS Code | next Reload Window |

Activation ends with a notice saying exactly that, printed only when the theme
or transparency actually changed. Outside a GNOME session — over SSH, say —
nothing can recolor the running desktop, so GNOME moves to a "log out and back
in" line and the login autostart applies it at the next login.

**Each theme's wallpaper is `~/Pictures/wallpapers/<theme>.jpg`** — nothing
in git, so a picture can be swapped or edited without a rebuild, and it is the
chat background in Telegram too. Activation says so under "Needs attention"
when a theme has none; the desktop then shows a plain color. A palette can
name a `wallpaper` asset to override the convention.

**Firefox page styling uses Stylus.** Install the
[Stylus extension](https://addons.mozilla.org/en-US/firefox/addon/styl-us/),
then use **Manage → Import styles** to select
`~/Documents/dotfiles/configs/firefox/page-styles.json`. It contains one enabled
**Dotfiles page styling** style. The editable source is
`configs/firefox/page-styles.user.css`; regenerate the JSON after source edits:

```bash
python3 scripts/repo/export-firefox-style.py
```

Home Manager supplies the palette colors and the native Home/New Tab rules
through `userContent.css`, using `configs/firefox/userContent.css` for the
internal-page styling that Stylus cannot reach. Rewaita supplies the browser
frame and layout through `userChrome.css`. Stylus keeps the installed copy, its
settings and site exclusions in the machine-local profile. The JSON contains
only the repository's style, without personal exclusions or browser settings.

For the first migration, install the style before activating the generation
that replaces the old page rules, then fully quit and restart Firefox. The
previously loaded website rules in `userContent.css` remain active until that
restart.
Check the usual websites and a site exclusion before retiring the previous
generation.

On an unreadable website, open the Stylus toolbar popup and the menu beside
**Dotfiles page styling**, then select **Exclude** for the domain. Clear that
exclusion to restore the style. For a temporary check, hold `Alt` while
clicking the style's checkbox to toggle it only in the current tab; a normal
checkbox click toggles the style globally. Exceptions are saved in Stylus,
without a rebuild or browser restart.

In the isolated Firefox 158 / Stylus 2.4.17 check, saving an exclusion also
temporarily cleared styling in other open tabs. Reloading those tabs restored
their styling; the saved exception still applied only to its intended site.

Use the JSON for the initial installation. To update an installed style while
retaining its site exclusions, open **Dotfiles page styling** in Stylus's
editor, replace its source with the full contents of `page-styles.user.css`,
and save. Reimporting the JSON replaces its saved exclusions. Keep the style's
name and namespace unchanged.

**Telegram needs one manual step.** AyuGram keeps the applied theme in its
encrypted `tdata`, which Home Manager does not write, but it reads a theme
chosen from a file again from that path at every start. So choose
`~/.local/share/dotfiles/theme/telegram/Dotfiles.tdesktop-theme` once, under
Settings → Chat Settings → Choose from file, and press Apply; every later
switch shows at AyuGram's next start.

**Obsidian needs one manual step per vault.** A vault is machine-local and may
be anywhere, so Home Manager cannot put a theme inside it; instead it keeps
one at a fixed path and the vault is linked to that path, once:

```bash
vault=~/Documents/Knowledge-Database
mkdir -p "$vault/.obsidian/themes"
ln -sfn ~/.local/share/dotfiles/theme/obsidian "$vault/.obsidian/themes/Dotfiles"
```

Then pick **Dotfiles** under Settings → Appearance → Themes, with the base
color scheme set to dark. That is the whole of it: Home Manager repoints what
is behind that path at every generation, so the link keeps working through
every later switch and never has to be remade. Until it exists, activation
names the vault under "Needs attention".

To tweak one app without editing a palette, add an override. A hex pins a
color; a function of the palette remaps one role to another and keeps doing so
in every theme:

```nix
dotfiles.theme.overrides.wezterm = r: { base = r.mantle; };
```

Overrides are part of the design, not a patch over a shortcoming: a palette
carries what a theme is, and an override carries what one app should do
differently. A theme can ship its own, and yours in `home.nix` win over those.

An override is checked the way a palette is. The app has to be one that
registers itself as themed, and a key has to be a role, an ANSI color, `alpha`
or one of that app's own keys — `highlights` for Neovim,
`colorCustomizations` for VS Code, `scheme` for Spotify, `variables` for
Obsidian and Vesktop. A misspelled role, a hex that lost its `#` and an alpha
outside 0.0–1.0 all fail the build with the layer, the app and the key named,
rather than becoming a line that quietly does nothing. What the check cannot
tell you is whether the app's own translator under `modules/theme/` reads that
role at all: one that has no slot for it drops it in silence.

#### Where the colors come from

The themes are this repository's own, started from palettes worth starting
from. They are free to diverge where the result looks better, and the
divergences are written down in the palette file that makes them.

- **gruvbox** — surfaces and text from Rewaita's Gruvbox Medium, so the
  desktop keeps the look it had before there was a palette; terminal colors
  from Gruvbox's own 16.
- **onedark** — surfaces and text from Rewaita's One Dark, with One Dark
  Pro's editor background and its terminal colors.
- **autumn-leaves** — ours: Gruvbox's structure in the colors of the
  wallpaper it is named after. Red-brown surfaces rather than neutral grays,
  a pastel cream text, copper and maple accents, and more contrast than
  Gruvbox at both ends. Its terminal colors keep Gruvbox's roles pulled toward
  the picture, with the magenta ANSI slot mapped to warm clay and the blue
  slot to smoky umber rather than cool hues. Its normal and bright colors
  remain distinct and legible on the dark background. Green is the one color the
  picture cannot give — its leaves are yellow — so it is a dry-leaf olive,
  kept bright, since a green goes dull against browns long before a warm
  color does.

There is no external theme framework behind this, on purpose. Collections
like Gogh give a terminal's 16 colors and nothing for GTK, Telegram, Obsidian
or Spotify, and generators like Stylix take the per-app overrides away. A
palette here is one file of hexes, pinned in this repository's history, and
adding a theme is adding one more.

#### Zsh

The prompt, zsh-syntax-highlighting's styles, the ghost text
zsh-autosuggestions draws ahead of the cursor and the completion listing all
come from the palette, generated into
`~/.local/share/dotfiles/theme/zsh.zsh`. A shell reads `.zshrc` once, so
that file is where the colors have to live: `.zshrc` sources it at startup
and re-sources it from `precmd` when its timestamp changed, which is how a
switch reaches the shells that are already open rather than only the next one.
The cost is one `zstat` per prompt.

The oh-my-zsh theme is `dotfiles`, generated rather than chosen from the
bundled ones. Every one of those writes its own `PROMPT` out of the
terminal's eight named colors, which no palette here controls; this one keeps
the layout of `flazz`, which the configuration used to select — host, path,
branch, caret — and writes it in `%F{#rrggbb}` instead, so the prompt follows
the theme in any terminal that can draw true color and not only in WezTerm,
whose ANSI colors come from the same palette anyway. The theme oh-my-zsh
loads is three lines long: the colors cannot live in it, because Home Manager
writes it as a symlink into the Nix store and every file there carries the
same epoch timestamp, which is the one thing the reload hook watches. It
sources the generated file instead.

The path is the `success` role, the branch the second accent, the caret the
accent and `error` for root, and a failed command's status appears on the
right in `error`. The marker for a dirty tree is
`error` too, rather than `warning`: a palette may make its warning the second
accent, and autumn-leaves does, which would leave the marker the color of the
brackets it sits between.

#### Sublime Text

The color scheme is generated into Sublime's own `Packages/User` directory
under the fixed name "Dotfiles", which is what Preferences select; Sublime
rereads the file when it changes, so a switch recolors an open window. The
hand-made Gruvbox scheme it replaced is gone, and the two choices worth
keeping from it — the softer background and the brighter plain text — are now
gruvbox's own overrides for this app.

Its syntax colors use the same semantic roles as the generated Neovim theme.
Markdown headings use the four palette-derived steps, while prose stays at the
plain text color; links, inline code, quotes and fenced blocks have their own
scopes. The mapping lives in `modules/theme/sublime-scheme.nix`.

Terminus has a separate generated settings file in that directory. It follows
the same palette live, including open terminal views: Terminus watches its
colors and rebuilds its own hidden color scheme. Its normal and bright ANSI
slots use the palette's distinct sets. Gruvbox keeps its former soft
background and bright text as Terminus overrides; `Terminus View` keeps its
native font setting.

#### Neovim

A theme names the plugin that carries it — gruvbox.nvim for gruvbox,
onedark.nvim for onedark — and gets the palette through that plugin's own
override option. A theme that names none, as autumn-leaves does, is drawn from
the palette by `configs/nvim/colors/dotfiles.lua`, which is where to adjust
how a generated colorscheme looks. Both plugins stay installed either way, so
switching is a restart rather than an install.

Transparency comes from transparent.nvim, set from the switch before the
plugin loads so its remembered state cannot win at startup; `:TransparentToggle`
still works for the rest of a session. Highlights can be overridden per group:

```nix
dotfiles.theme.overrides.neovim = { highlights.Comment = { fg = "#fabd2f"; }; };
```

On a machine with this configuration but no Home Manager — a remote host the
Lua tree was copied to — there is no generated palette, and the editor starts
in onedark rather than failing.

#### VS Code

The editor always runs the theme called "Dotfiles", which is what
`configs/vscode/settings.json` selects and what never changes. Behind the name
is a small local extension Home Manager builds and links in: for a theme that
names a native extension it is that extension's own theme, renamed — Gruvbox
Dark Hard for gruvbox, One Dark Pro for onedark, both taken from the
extension's `contributes.themes` rather than a file name guessed here — and
for a theme that names none, as autumn-leaves does, it is drawn from the
palette by `modules/theme/vscode-theme.nix`. Both upstream extensions stay
installed, so they can also be selected directly, and extensions installed by
hand are untouched.

The generated theme gives Markdown headings the same four palette-derived
steps as Neovim and Sublime, with quieter links, inline code, quotes and list
markers. VS Code's bundled Markdown grammar supplies the heading-level scopes.

Transparency reaches VS Code the same way it reaches Spotify, Sublime Text
and Obsidian: Electron never gives the window an alpha channel, so Blur my
Shell fades it from the compositor, text included.

The editor reads a theme only at startup, so a switch applies at the next
Reload Window. VS Code's own color keys are an override of their own, which is
merged into the contributed theme rather than written into the settings file
the editor has to keep saving to:

```nix
dotfiles.theme.overrides.vscode.colorCustomizations = {
  "editor.background" = "#1d2021";
};
```

#### Spotify

Spicetify takes eighteen named slots and writes them into the client's CSS.
Fourteen are a role; the other four — a card, its shadow, the neutral "misc"
line and the hover fill above a selection — are a step between two roles, so
`modules/theme/spotify-scheme.nix` mixes them. A theme can pin any slot
through its `spotify.scheme` override. Spicetify bakes the result into the client at activation, so a
switch shows at the next Spotify launch.

#### Obsidian

The theme is generated to `~/.local/share/dotfiles/theme/obsidian/` under the
fixed name **Dotfiles**; linking a vault to it is the one-time step above.
Activation reports any vault it knows about — the repositories
`dotfiles.repositories` clones — that has no link yet, and Obsidian reads a
theme once at launch, so a switch shows at its next start.

Its chrome sits a shade *above* the note rather than below it: ribbon, tabs
and status bar are lighter than the page, which is the one app here that reads
the roles that way, and is how the hand-made Autumn Glass theme it replaced
was drawn.

Solid colors only: Obsidian's own translucent-window setting stays off,
because Chromium redraws that window with glitches on GNOME Wayland while it
moves. The transparency switch still reaches the window, through Blur my Shell
rather than through the theme — the compositor fades and blurs it from
outside, so Obsidian keeps drawing an ordinary opaque window and the blur
settles the wallpaper that was too busy to write over. Text fades with it, as
it does for every window on that list.

#### Telegram

A Telegram theme sets hundreds of colors, and most have no fallback: one left
out stays the stock light theme's. So `modules/theme/telegram-keys.nix` names
every key in terms of the palette. It was derived once from the hand-made
Autumn Glass theme the generated one replaced, each color fitted to the nearest mix
of two of its roles with the author's alpha kept, so that painting carries
over to every palette; the eight per-user colors come from the palette's ANSI
colors instead. With transparency off the surfaces go solid and only the faint
alphas — ripples, shadows — stay. The chat background is the theme's
wallpaper as it would look through the window: the chat list covers the left
third, so that part is cropped away and what is left lines up with the
picture behind the window, blurred, because a drawing is too busy to read
messages over, and pulled halfway toward the theme's background, so a message
over it stays legible. That is why the theme is packed during activation rather than
built by Nix — the picture is a file in the home directory, not part of the
generation — and re-encoding it also keeps the theme under Telegram's 5 MB
limit, which a wallpaper alone often exceeds. The crop, the blur and the
dimming are three constants at the top of `modules/theme/telegram.nix`, which
owns all of this; AyuGram's own module only sets
`dotfiles.theme.telegram.enable`, because none of the theming is about the
VPN. A theme whose wallpaper is missing gets one solid color. Either way it
is a still background, never a tile.

#### Vesktop

Discord names a few hundred CSS variables, but every one of them is a step of
a numbered family: `--background-base-lower` is `var(--neutral-69)`, a hovered
row is `hsl(var(--opacity-12-hsl)/0.12)`. So
`modules/theme/vesktop-theme.nix` writes the families rather than the tokens,
and everything Discord derives from them follows, including whatever it
renames next.

Discord numbers its families twice. The older numbering runs 100 to 900, a
step's number being its lightness from near-white to black, which is the order
the roles are already in: text at 230, muted at 360, the message box at 560,
the window at 600, the darkest panel at 660. The visual refresh replaced it
with a hundred-step numbering — `--neutral-69`, `--red-new-38` — and that is
what Discord reads now, so the same walk of roles is written there too:
message text at 4, the quieter text at 16 and 23, a raised surface at 64, the
window at 69 and the server bar at 73. The accent sits where Discord paints
its buttons, error, warning, success and the second accent where it reads them
as text, and the ANSI palette where it colors a code block. Discord's own
`.visual-refresh` class re-derives the old numbering from the new one, and a
class outranks a bare `:root`, so the block is scoped `:root:root` and a step
is the color the palette chose whichever way the client reaches it.

The theme is written to `~/.config/vesktop/themes/Dotfiles.css`. **Enable
`Dotfiles` once** under Settings → Themes; Vencord keeps that list in its own
settings file, which it rewrites itself, so activation never touches it and
the notice names Vesktop until it is enabled. After that it is live: Vencord
watches that directory, so a switch recolors a running client with no restart.

Solid colors only, like Obsidian, and for the same reason with one more on
top: Vencord can make the window translucent, but that is the same Chromium on
GNOME Wayland, and its own setting warns it "stops the window from being
resizable as a side effect". Blur my Shell fades the window instead.

### GNOME through Rewaita

Rewaita applies a palette to GTK, GNOME Shell and Firefox, and that palette is
generated from the theme: one file per theme in `~/.local/share/rewaita/dark/`,
named `Dotfiles <theme>`. GTK surfaces use 90% opacity while transparency is
on, with accent borders disabled. The bottom app row in GNOME's Overview uses
the palette's solid background color. The theme also declares GNOME's accent,
which is how Rewaita picks the color the desktop highlights with, and the icon
theme that carries it into Files and application launchers.
The first activation adds the User Themes extension, so log out and back in
once; newly opened GTK applications and a fully restarted Firefox then use the
generated theme. Rewaita's Fine Tune page remains mutable and its edits
survive activation: only the theme, transparency and accent keys are merged
into its preferences. Selecting a different palette in its window is therefore
temporary, because the theme's own palette is restored at the next switch or
login.

Unlike the Flatpak path in the upstream guide, this setup needs no privileged
filesystem override: Home Manager installs the native Nix package. Its mutable
palettes and preferences live under `~/.local/share/rewaita/`; generated GTK
and Shell CSS stays in the native locations Rewaita manages.

### GPU-accelerated programs

Run the `nix-gpu` bootstrap phase after `home-manager`, and again whenever
activation warns that the GPU drivers need an update:

```bash
./scripts/bootstrap.sh install nix-gpu
```

Nix-built programs cannot use a non-NixOS distro's GPU drivers. WezTerm
cannot open a window without them, so `targets.genericLinux.gpu` is enabled
and the phase creates its root-owned `/run/opengl-driver` link. MPV also carries
drivers from Nixpkgs in its own wrapper and finds the GPU without the link. On a machine whose GPU it still
cannot reach, video output falls back through software rendering rather than
disappearing — the picture stays, the Anime4K shaders do not.

Those drivers are Mesa, which covers AMD and Intel. **A machine using the
proprietary Nvidia driver is not covered**, and cannot be by this route: that
driver's userspace has to match the running kernel module version exactly, so
it cannot come from a pinned flake without knowing the machine. Symptoms are
the ones above — no GPU device found, then software rendering and no working
Anime4K.

For that case, or for a machine where some other Nix program also needs the
GPU, switch to system-wide drivers instead of MPV's wrapper. Enable Home
Manager's own module — `targets.genericLinux.gpu.enable`, plus
`nvidia.enable`, `nvidia.version`, and `nvidia.sha256` for the proprietary
driver — activate, then create the system link once:

```bash
sudo "$(readlink -f ~/.nix-profile/bin/non-nixos-gpu-setup)"
```

That command exists only once that module is enabled. It points
`/run/opengl-driver` at the Nixpkgs drivers, where every Nix program looks,
and re-running it is how you update them after a `flake.lock` bump that moves
the driver packages. Activation checks the link and prints the command when it
is missing or stale; it never escalates on its own. The link survives reboots
because the command installs a `systemd-tmpfiles` rule under
`/etc/tmpfiles.d/` and a Nix GC root for the drivers, not a one-off symlink.

#### On a new machine: try the wrapper first

The wrapper is the default because it needs no root. The fallback is a
deliberate, remembered decision, not a failure to fix:

1. After the first activation, play something with Anime4K in MPV. If the
   picture uses the GPU and the shaders run, keep the wrapper.
2. If it doesn't, switch to the system-wide module above and run the `sudo`
   command once. Stop fighting the wrapper at that point: the module is the
   supported route.
3. Switch as well if Nix-built desktop applications turn out to need the GPU.
   VS Code, Obsidian, Spotify and AyuGram come from Nix and are *not* covered
   by MPV's wrapper, so sluggish rendering in them is the other trigger.

Enabling `targets.genericLinux` for GNOME also enables its GPU module by
default, so the GNOME configuration sets `targets.genericLinux.gpu.enable`
explicitly. Switching means flipping that one value to `true`.

### Running phases individually

```bash
./scripts/bootstrap.sh status            # inspect everything, change nothing
./scripts/bootstrap.sh status docker     # inspect one phase
./scripts/bootstrap.sh install nix       # run one phase
./scripts/bootstrap.sh uninstall docker  # remove one phase's state
```

`nix`, `yt-dlp`, `docker`, `login-shell`, and `apparmor` support `uninstall`; the others own
nothing safely removable. Docker's uninstall is a full reset — it deletes all
local images, containers, and volumes. The
[bootstrap policy](docs/DECISIONS.md#bootstrap-policy) is the contract every
phase follows.

### After editing the configuration

Re-activate the user environment through the same dispatcher:

```bash
./scripts/bootstrap.sh install home-manager
```

## Projects and archives

Home Manager creates `~/Projects`, `~/Documents`, `~/Junk`, `~/Memos` and the
archive root. It clones `Uni-Mobile`, `Uni-Julia`, `Uni-AI`, `Uni-Bioinformatics`,
`freebooru` and `scripts` into Projects, and `keepass` and `knowledge-database`
into Documents, all from the `sorrtory` GitHub account.

Select repositories in `home.nix` using home-relative paths and clone URLs:

```nix
dotfiles.repositories = {
  "Projects/example" = "https://github.com/owner/example.git";
};
```

Activation clones missing projects, leaving existing paths and local changes
untouched. It never pulls or deletes projects. A failed clone prints a warning;
fix connectivity or Git authentication and activate again to retry.
The `keepass` checkout created by secret recovery is reused without modification.

The manual `~/.local/bin/archive` command moves a directory's contents,
including hidden files, into `<root>/<name>/<date-and-time>/`:

```bash
archive ~/Downloads
archive                        # the current directory's contents
archive --force ~/Downloads    # no question, for scripts and keybindings
archive -z ~/Downloads         # one .7z instead of a directory
archive -e ~/Downloads         # encrypted, file names included
archive -k ~/Downloads         # copy instead of moving; the source stays
archive --to /run/media/z/backup ~/Downloads
```

It shows what it is about to move and where, and waits for an answer before
moving anything:

```text
  /home/z/Downloads
  -> /home/z/Archive/Downloads/2026-09-18_02-29-04

    2.9M  movie.mkv
    391K  photos/
    2.0K  notes.txt
          ... and 23 more

  30 items, 3.3M

Move the contents of /home/z/Downloads? [y/N]
```

No is the default and end of input is a No, so a run with nothing attached to
its input archives nothing rather than something unintended. `--force` skips
the question, never the password.

The archive root is `--to` when given, then `ARCHIVE_ROOT`, then
`dotfiles.archive.root`, which activation also creates so the command and the
configuration cannot disagree:

```nix
dotfiles.archive.root = "/run/media/z/backup/Archive";
```

Within one filesystem the move is `rename(2)`: instant whatever the size, and
hard links between archived files survive. Across filesystems it copies,
compares both sides by checksum, and removes the source only once they match —
so a cross-device archive needs room for both copies until it finishes. Either
way the source directory itself stays, and each run archives under its own
name: a second run in the same second becomes `<date-and-time>-2` rather than
merging into the first. An empty directory is not archived at all. Archiving
the root itself, its children or its ancestors is rejected.

`--keep` (`-k`) copies the contents instead of moving them, leaving the source
exactly as it was. Within one filesystem the copy is `cp --reflink=auto`, so on
a copy-on-write filesystem — btrfs here — it shares storage with the source
until one of them changes, and costs no time and almost no space; on ext4 or xfs
it falls back to a real copy. Across filesystems it is the same verified rsync
copy as a move, with the removal left out. Hard links between archived files
survive either way, because one `cp` covers the whole tree and
`--preserve=links` only relates the files of a single invocation.

`--keep` is for a snapshot taken before a risky change. It is **not a backup**:
every run is a full copy under its own timestamp, with no versioning,
deduplication, pruning or scheduling, and a copy on the same disk survives
nothing that disk does not. See
[docs/DECISIONS.md](docs/DECISIONS.md) for the direction backups take instead.

For cross-filesystem and compressed runs, the entries shown in the plan are
moved first into a temporary holding directory on the source filesystem. This
freezes the set that is copied or compressed. A file arriving at the original
directory after that point stays there for the next run instead of being
deleted with the current archive. A failed run restores held entries whenever
their original names are still free and reports the holding path for any name
that a newly arrived entry has occupied.

`--keep` removes nothing, so it freezes nothing: no holding directory is
created, and an entry arriving mid-run may be included in the archive. Nothing
is verified on a same-filesystem kept copy either — the originals are still
there to compare against, and re-reading every byte would throw away exactly
what `--reflink` just saved.

`-z` writes one `<date-and-time>.7z`; `-e` encrypts it and its file names, and
implies `-z`. Open either with `7zz x`. Compression **does not preserve hard
links** — no archive format stores them — which is why it is a flag and not the
default.

A symlink pointing inside the archived directory stays a symlink, because its
target is in the archive too and it still resolves once extracted. One pointing
outside becomes a real file, so the archive stands alone, but only when its
target is a regular file under `$HOME` on the same filesystem. That bound is
what stops a stray link pulling in a mounted vault, a removable disk or a
system path. Every out-of-tree link is named in the plan before you answer.

Resolving a link needs a staging mirror on the source's own filesystem, which a
moved source always has beside it. A directory that is its own mount — an
unlocked vault is the case that matters — does not, so `--keep` refuses such a
run by name rather than writing the tree out beside the mount in cleartext.
Where no link qualifies for resolution, which is the ordinary case, no mirror is
built at all and the archive is read straight from the tree.

`-e` asks for the password on the terminal, twice, because 7-Zip asks once with
no confirmation and nothing can open the archive afterwards without that exact
string. `ARCHIVE_ASKPASS` names a command that prints the password instead, for
a scripted archive. Verifying an encrypted archive puts the password in the
`7zz` command line for the moment it runs; see [docs/DECISIONS.md](docs/DECISIONS.md).

## Junk

`~/Junk` is where things on their way out are staged instead of being deleted
outright: a config that was replaced, a checkout that is no longer built, a
directory whose purpose was forgotten. Activation creates it and nothing else
in this repository ever reads, writes or empties it — deciding when a thing is
truly gone stays manual.

It is not the archive, and the two do not replace each other. The archive
command retires the *contents* of a directory you intend to keep, under a
dated path, verified and optionally compressed. `~/Junk` holds things nobody
intends to keep, in whatever shape they were in when they were moved there.

## Memos

`~/Memos` is where quick notes are kept. Sublime Text is what writes them: a
scratch buffer that turns out to be worth keeping gets saved here when the
editor is cleaned out, instead of living indefinitely as an unsaved tab. Like
`~/Junk`, activation only creates the directory — nothing in this repository
writes to it or prunes it.

## Development

Enable the tracked pre-commit hook once after cloning — it is required:

```bash
git config --local core.hooksPath .githooks
```

The hook validates bootstrap phase structure and scans staged changes for
secrets. Both checks also run on demand:

```bash
./scripts/repo/check-bootstrap-phases.sh --staged
./scripts/repo/check-secrets.sh --staged
```

Run the test suite for the repository tooling:

```bash
for test in tests/*.sh; do "$test"; done
```

Evaluate and build the user environment without activating it:

```bash
nix flake check
nix build .#homeConfigurations.z.activationPackage
```

The scanner uses the gitleaks version pinned by `flake.lock`. It rejects common
hardcoded secrets, private age identities, and plaintext WireGuard private keys,
while allowing SOPS ciphertext and public age recipients. It supplements
deliberate review of high-risk changes — files under `secrets/`, `.env`-style
files, private keys, tokens, decrypted output, and secret values inside Nix
expressions — it does not prove content is safe to publish.

## Project guidance

- [CONTEXT.md](CONTEXT.md) defines canonical vocabulary.
- [docs/DECISIONS.md](docs/DECISIONS.md) records ownership and policy.
- [`.scratch/`](.scratch/) tracks unfinished specs and issues.
- [docs/SOFTWARE.md](docs/SOFTWARE.md) maps software to its installation mechanism.
- [docs/WORKAROUNDS.md](docs/WORKAROUNDS.md) records each Nixpkgs workaround and what must happen before it goes.
- [AGENTS.md](AGENTS.md) contains agent operating rules.
- [docs/STAGING.md](docs/STAGING.md) covers the staging VM.

This repository is intended to become public. Never add plaintext secrets or a
private age identity.
