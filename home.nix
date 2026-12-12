{ ... }:

{
  imports = [
    ./modules/apparmor.nix
    ./modules/desktops/gnome.nix
    ./modules/packages.nix
    ./modules/directories.nix
    ./modules/scripts.nix
    ./modules/programs/ayugram.nix
    ./modules/programs/direnv.nix
    ./modules/programs/firefox.nix
    ./modules/programs/git.nix
    ./modules/programs/mpv.nix
    ./modules/programs/neovim.nix
    ./modules/programs/nomacs.nix
    ./modules/programs/obsidian.nix
    ./modules/programs/ssh.nix
    ./modules/programs/sing-box
    ./modules/programs/spotify.nix
    ./modules/programs/sublime-text.nix
    ./modules/programs/tealdeer.nix
    ./modules/programs/tmux.nix
    ./modules/programs/vault.nix
    ./modules/programs/ventoy.nix
    ./modules/programs/vpnized-apps
    ./modules/programs/vesktop.nix
    ./modules/programs/vscode.nix
    ./modules/programs/wezterm.nix
    ./modules/programs/yazi.nix
    ./modules/programs/zsh.nix
    ./modules/secrets.nix
    ./modules/theme
  ];

  home.username = "z";
  home.homeDirectory = "/home/z";
  home.stateVersion = "26.05";

  dotfiles.repositories = {
    "Projects/scripts" = "git@github.com:sorrtory/scripts.git";
    "Documents/keepass" = "git@github.com:sorrtory/keepass.git";
    "Documents/Knowledge-Database" = "git@github.com:sorrtory/knowledge-database.git";
  };

  # A non-NixOS distro. Among other things this puts the profile's share
  # directory into the login session's XDG_DATA_DIRS, which is how GNOME finds
  # Nix-installed Shell extensions and desktop entries.
  targets.genericLinux.enable = true;
  # GPU drivers for every Nix program, through a root-owned /run/opengl-driver
  # that the nix-gpu bootstrap phase creates with sudo. WezTerm is what forced
  # it: without drivers it cannot open a window at all. See docs/DECISIONS.md.
  targets.genericLinux.gpu.enable = true;

  # The palette every themed app follows (modules/theme/palettes: gruvbox,
  # autumn-leaves, yoitsu) and whether they are translucent. Per-app tweaks go
  # in dotfiles.theme.overrides. The notice at the end of activation says what
  # picked the switch up and what needs a restart.
  dotfiles.theme.name = "yoitsu";
  dotfiles.theme.transparency = false;

  # The terminal Ctrl+Alt+T runs or raises: "wezterm" or Fedora's "ptyxis".
  dotfiles.terminal = "wezterm";

  dotfiles.localProxy.enable = true;
  dotfiles.vpnizedApps.vesktop.enable = true;
  # AyuGram replaces the official Telegram client; calls need UDP, so it is
  # a VPNized app rather than a plain proxy wrapper. Login and session state
  # stay machine-local.
  dotfiles.vpnizedApps.ayugram.enable = true;

  programs.chromium = {
    enable = true;
    extensions = [ "ddkjiahejlhfcafbddmgiahcphecmpfh" ]; # uBlock Origin Lite
  };

  programs.home-manager.enable = true;
}
