# Adapted from One Dark. The forest in yoitsu.jpg sets the blue-gray surfaces
# and icy highlights.
# Holo's coat, hair and sash add brown-black, pale amber and muted violet.
let
  lilac = "#bca8d0";
  paleLilac = "#dbc8e9";
  roles = rec {
    base = "#222633";
    mantle = "#221e24";
    surface = "#30374b";
    overlay = "#3e455d";
    text = "#d4d9e2";
    subtext = "#aab4c4";
    muted = "#96a2b7";
    accent = "#6ebbf7";
    accent2 = "#9dcfff";
    link = lilac;
    linkHover = paleLilac;
    linkDestination = muted;
    error = "#e38a97";
    warning = "#dfba78";
    success = "#d7ac8e";
    info = "#92bbc7";
  };
in
{
  inherit roles;

  assets = {
    gnomeAccent = "blue";
    iconTheme = "Yaru-blue-dark";
  };

  overrides = {
    neovim = colors: {
      highlights = {
        Constant.fg = colors.magenta;
        Boolean.fg = colors.magenta;
        Number.fg = colors.magenta;
        Float.fg = colors.magenta;
      };
    };

    obsidian = colors: {
      variables = {
        inline-title-color = "#8baecc";
        h1-color = "#8baecc";
        h2-color = "#8aa7c2";
        h3-color = "#a9a0bb";
        h4-color = "#91a7b5";
        text-on-accent = colors.base;
      };
    };

    # Sublime uses error and warning for common syntax such as keywords,
    # types and functions. Use softer shades for these repeated colors.
    sublime-text = colors: {
      error = "#ce9aa8";
      warning = "#cfb38b";
      accent2 = colors.magenta;
    };

    # Telegram uses accent for fills behind white labels. Its outgoing
    # selection mixes the info color into the fill.
    telegram = {
      accent = "#244b74";
      info = "#4d92a3";
      outgoingBubble = "#384963";
    };

    vscode = colors: let
      sidebar = "#1a1e2b";
      chrome = "#212637";
      field = "#394563";
      fieldBorder = "#506080";
      added = "#a4c7b2";
    in {
      markdownHeading1 = "#58a7f5";
      colorCustomizations = {
        "editor.selectionBackground" = "#3b4d70";
        "editor.inactiveSelectionBackground" = "#313c55";
        "activityBar.background" = sidebar;
        "sideBar.background" = sidebar;
        "sideBarSectionHeader.background" = chrome;
        "titleBar.activeBackground" = chrome;
        "titleBar.inactiveBackground" = chrome;
        "editorGroupHeader.tabsBackground" = chrome;
        "tab.inactiveBackground" = chrome;
        "tab.border" = chrome;
        "panel.background" = chrome;
        "statusBar.background" = chrome;
        "statusBar.noFolderBackground" = chrome;
        "commandCenter.background" = field;
        "commandCenter.activeBackground" = field;
        "commandCenter.border" = fieldBorder;
        "commandCenter.activeBorder" = colors.accent;
        "input.background" = field;
        "input.border" = fieldBorder;
        "input.placeholderForeground" = colors.subtext;
        "dropdown.background" = field;
        "dropdown.border" = fieldBorder;
        "quickInput.background" = chrome;
        "editorWidget.background" = chrome;
        # Codex uses the menu surface for its composer in the VS Code webview.
        "menu.background" = "#2b3042";
        "gitDecoration.ignoredResourceForeground" = "#858585";
        "gitDecoration.untrackedResourceForeground" = added;
        "gitDecoration.addedResourceForeground" = added;
        "gitDecoration.modifiedResourceForeground" = colors.warning;
        "gitDecoration.stageModifiedResourceForeground" = colors.warning;
      };
    };
  };

  ansi = {
    black = roles.overlay;
    red = roles.error;
    green = roles.success;
    yellow = roles.warning;
    blue = roles.accent;
    magenta = lilac;
    cyan = roles.info;
    white = roles.text;
    brightBlack = roles.muted;
    brightRed = "#ef9eab";
    brightGreen = "#efd0b1";
    brightYellow = "#efd29b";
    brightBlue = roles.accent2;
    brightMagenta = paleLilac;
    brightCyan = "#b4d7e3";
    brightWhite = "#eef2fa";
  };
}
