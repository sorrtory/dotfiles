{ config, lib, pkgs, ... }:

let
  configRoot = "${config.home.homeDirectory}/Documents/dotfiles/configs/vscode";

  theme = config.dotfiles.theme;
  colors = theme.forApp "vscode";
  themeFile = "${theme.dataDir}/vscode.json";

  # The theme extensions a palette may name. A palette carries only the
  # publisher-qualified id, because a palette file is plain data and never
  # sees `pkgs`; this is where an id becomes a package, the way
  # configs/nvim resolves a colorscheme name to a lazy.nvim plugin.
  nativeExtensions = {
    "jdinhlife.gruvbox" = pkgs.vscode-extensions.jdinhlife.gruvbox;
    "zhuangtongfa.material-theme" = pkgs.vscode-extensions.zhuangtongfa.material-theme;
  };

  native = theme.assets.vscode or null;

  nativePackage =
    if native == null then null
    else nativeExtensions.${native.extension}
      or (throw "modules/programs/vscode: theme \"${theme.name}\" names extension \"${native.extension}\", which is not in nativeExtensions");

  # VS Code's own color-customization keys, as an app override rather than a
  # role: `dotfiles.theme.overrides.vscode.colorCustomizations`, the same
  # escape hatch `highlights` is for Neovim. They are merged into the theme
  # the local extension contributes, which is the one place that can hold
  # them without rewriting the operator's live settings.json.
  colorCustomizations = colors.colorCustomizations or { };
  customizationsJson = pkgs.writeText "vscode-color-customizations.json"
    (builtins.toJSON colorCustomizations);

  # A theme the palette draws itself, for a palette with no native extension.
  generatedTheme = pkgs.writeText "dotfiles-color-theme.json"
    (import ../theme/vscode-theme.nix { inherit lib colors; });

  # Word operators read as keywords in every palette, including native
  # themes. Match grammar scopes rather than logical operators globally:
  # JS/C/C++ use logical for symbols too. Ruby, PHP and PowerShell share
  # scopes between words and symbols, so those logical symbols follow suit.
  wordOperatorScopes = pkgs.writeText "vscode-word-operator-scopes.json"
    (builtins.toJSON [
      "keyword.operator.logical.python"
      "keyword.operator.logical.lua"
      "keyword.operator.logical.ruby"
      "keyword.operator.logical.perl"
      "keyword.operator.logical.php"
      "keyword.operator.logical.powershell"
      "keyword.operator.comparison.powershell"
      "keyword.operator.bitwise.powershell"
      "keyword.operator.unary.powershell"
      "keyword.operator.expression"
      "keyword.operator.type.asserts"
      "keyword.operator.type.modifier"
      "keyword.operator.new"
      "keyword.operator.delete"
      "keyword.operator.instanceof"
      "keyword.operator.as.php"
      "keyword.operator.type.php"
      "keyword.operator.wordlike"
      "keyword.operator.wordlike keyword.operator"
      "keyword.operator.sizeof"
      "keyword.operator.alignof"
      "keyword.operator.alignas"
      "keyword.operator.noexcept"
      "keyword.operator.typeid"
      "keyword.operator.functionlike"
      "keyword.operator.isa.julia"
      "keyword.operator.relation.in.julia"
    ]);

  extensionPublisher = "dotfiles";
  extensionName = "dotfiles-theme";
  extensionId = "${extensionPublisher}.${extensionName}";

  manifest = pkgs.writeText "package.json" (builtins.toJSON {
    name = extensionName;
    displayName = "Dotfiles theme";
    description = "The color theme declared in home.nix; see modules/theme.";
    publisher = extensionPublisher;
    version = "1.0.0";
    engines.vscode = "^1.70.0";
    categories = [ "Themes" ];
    contributes.themes = [{
      label = "Dotfiles";
      uiTheme = "vs-dark";
      path = "./themes/dotfiles-color-theme.json";
    }];
  });

  # Resolve a native theme from its extension's manifest, or render the palette.
  themeJson = pkgs.runCommand "dotfiles-vscode-theme.json"
    { nativeBuildInputs = [ pkgs.jq ]; }
    ''
      ${if nativePackage == null then ''
        sourceTheme=${generatedTheme}
      '' else ''
        src=${nativePackage}/share/vscode/extensions/${native.extension}
        path=$(jq -r --arg label ${lib.escapeShellArg native.theme} \
          '.contributes.themes[] | select(.label == $label) | .path' "$src/package.json")
        if [[ -z $path || $path == null ]]; then
          echo "modules/programs/vscode: ${native.extension} contributes no theme called ${native.theme}" >&2
          jq -r '.contributes.themes[].label' "$src/package.json" >&2
          exit 1
        fi
        sourceTheme="$src/$path"
      ''}

      # The name is what VS Code lists and what settings.json selects. Reuse
      # the source theme's keyword shade for word operators; color overrides
      # still win over the source theme's workbench colors.
      jq --slurpfile extra ${customizationsJson} \
        --slurpfile words ${wordOperatorScopes} '
          def scopes:
            .scope // [] | if type == "string" then split(",") | map(gsub("^\\s+|\\s+$"; "")) else . end;
          ([.tokenColors[] | select(scopes | index("keyword")) | .settings.foreground // empty] | last)
            // error("Dotfiles source theme has no keyword foreground") as $keyword |
          .name = "Dotfiles" |
          .colors = ((.colors // {}) + $extra[0]) |
          .tokenColors += [{ name: "Word operators", scope: $words[0], settings: { foreground: $keyword } }]
        ' \
        "$sourceTheme" > "$out"
    '';

  # Keep the extension's store path stable across palettes. If its path changes,
  # Home Manager rebuilds extensions.json and an open VS Code clears the selected
  # theme when it sees the extension temporarily disappear.
  dotfilesTheme = pkgs.runCommand "vscode-extension-${extensionId}" {
    version = "1.0.0";
    passthru = {
      vscodeExtUniqueId = extensionId;
      vscodeExtPublisher = extensionPublisher;
      vscodeExtName = extensionName;
    };
    meta.description = "The Dotfiles VS Code color theme";
  } ''
    dir="$out/share/vscode/extensions/${extensionId}"
    mkdir -p "$dir/themes"
    cp ${manifest} "$dir/package.json"
    ln -s ${lib.escapeShellArg themeFile} "$dir/themes/dotfiles-color-theme.json"
  '';
in
{
  programs.vscode = {
    enable = true;
    # The stable builder still replaces ripgrep at its pre-1.122 path, but
    # 1.144.0 ships ripgrep-universal with a platform subdirectory. Backport
    # the corrected path from unstable while keeping the stable package.
    # Remove this override when stable's builder knows the new layout.
    package = if pkgs.vscode.version != "1.144.0" then pkgs.vscode else
      pkgs.vscode.overrideAttrs (old:
        let
          oldPath = "@vscode/ripgrep/bin/rg";
          newPath = "@vscode/ripgrep-universal/bin/linux-x64/rg";
        in {
          postPatch =
            assert lib.assertMsg (lib.hasInfix oldPath old.postPatch)
              "VS Code's Nixpkgs ripgrep path changed; review docs/WORKAROUNDS.md and remove the override";
            lib.replaceStrings [ oldPath ] [ newPath ] old.postPatch;
        });

    # The default profile only, so mutableExtensionsDir stays on: Home
    # Manager links these three in and leaves everything installed by hand
    # in place. The two upstream theme extensions are declared because the
    # Dotfiles theme is built out of them, and because the operator can still
    # pick them directly.
    profiles.default.extensions =
      [ dotfilesTheme ] ++ lib.attrValues nativeExtensions;
  };

  # VS Code reads the current JSON at startup and on Reload Window.
  xdg.dataFile."dotfiles/theme/vscode.json".source = themeJson;

  dotfiles.theme.apps.vscode = {
    label = "VS Code";
    apply = "restart";
    restartNote = "Reload Window";
  };

  xdg.configFile."Code/User/settings.json".source =
    config.lib.file.mkOutOfStoreSymlink "${configRoot}/settings.json";

  xdg.configFile."Code/User/keybindings.json".source =
    config.lib.file.mkOutOfStoreSymlink "${configRoot}/keybindings.json";

  # VS Code bundles its own Electron, whose sandbox needs a user namespace on
  # Ubuntu, or the editor aborts at startup. Its network uses the local HTTP
  # proxy from settings.json rather than the VPN capture namespace.
  dotfiles.apparmor.usernsAllowances.vscode = {
    executable = "${config.programs.vscode.package}/lib/vscode/code";
    usedBy = [ config.programs.vscode.package ];
  };
}
