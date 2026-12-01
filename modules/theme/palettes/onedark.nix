# One Dark's surfaces take their blue-gray hue from the shadows and trees in
# onedark.jpg. Snow gives the text and links their cool highlights. Teal marks
# information, and violet stays in the terminal and syntax colors.
let
  roles = {
    base = "#222633";
    mantle = "#1b1f2c";
    surface = "#30374b";
    overlay = "#3a455d";
    text = "#d4d9e2";
    subtext = "#aab4c4";
    muted = "#96a2b7";
    accent = "#6ebbf7";
    accent2 = "#9dcfff";
    error = "#e87983";
    warning = "#dfb879";
    success = "#9bc889";
    info = "#70bdc7";
  };
in
{
  inherit roles;

  assets = {
    gnomeAccent = "blue";
    iconTheme = "Yaru-blue-dark";
    neovim = { colorscheme = "onedark"; style = "darker"; };
    vscode = {
      extension = "zhuangtongfa.material-theme";
      theme = "One Dark Pro";
      paletteWorkbench = true;
    };
  };

  overrides = {
    # onedark.nvim maps its purple syntax color to the second accent.
    neovim = colors: { accent2 = colors.magenta; };

    # Telegram uses accent for fills behind white labels and accent2 for
    # link text. Its outgoing selection mixes the info color into the fill.
    telegram = {
      accent = "#244b74";
      info = "#4d92a3";
    };
  };

  ansi = {
    black = roles.overlay;
    red = roles.error;
    green = roles.success;
    yellow = roles.warning;
    blue = roles.accent;
    magenta = "#c996e3";
    cyan = roles.info;
    white = roles.text;
    brightBlack = roles.muted;
    brightRed = "#ff9aa1";
    brightGreen = "#b6df9e";
    brightYellow = "#f1d29a";
    brightBlue = roles.accent2;
    brightMagenta = "#deaef2";
    brightCyan = "#9cdae3";
    brightWhite = "#eef2fa";
  };
}
