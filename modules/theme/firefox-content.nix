{ lib }:

# The palette's roles as custom properties in userContent.css. The page rules
# installed in Stylus use these colors without carrying a second palette.
# Each role becomes `--dotfiles-<role>` on every page's root. The prefix keeps
# them clear of a site's own variables; a page can read them, as it can
# already tell its background was cleared.

colors:
let
  roles = [
    "base" "mantle" "surface" "overlay"
    "text" "subtext" "muted"
    "accent" "accent2"
    "error" "warning" "success" "info"
  ] ++ lib.optionals (colors ? link) [ "link" ]
    ++ lib.optionals (colors ? linkHover) [ "linkHover" ];
in
''
  /* Generated from the dotfiles.theme palette by modules/theme/firefox-content.nix. */
  :root {
    --dotfiles-page-background: ${if colors.alpha.window >= 1.0 then colors.base else "transparent"} !important;
    --dotfiles-sidebar-background: ${if colors.alpha.window >= 1.0 then colors.mantle else "transparent"} !important;
    --dotfiles-glass-background: ${if colors.alpha.window >= 1.0 then colors.surface else "color-mix(in srgb, var(--dotfiles-surface) 80%, transparent)"} !important;
  ${lib.concatMapStrings (role: "  --dotfiles-${role}: ${colors.${role}} !important;\n") roles}}

  @-moz-document url("about:home"), url("about:newtab") {
    :root {
      --newtab-background-color: ${if colors.alpha.window >= 1.0 then colors.base else "transparent"} !important;
      --newtab-text-primary-color: ${colors.text} !important;
      --newtab-text-secondary-color: ${colors.subtext} !important;
      --newtab-background-color-secondary: ${colors.surface} !important;
      --newtab-element-hover-color: ${colors.overlay} !important;
      --newtab-primary-action-background: ${colors.accent} !important;
      --newtab-primary-action-color: ${colors.base} !important;
    }
    html, body {
      background-color: var(--newtab-background-color) !important;
      color: var(--newtab-text-primary-color) !important;
    }
  }
''
+ lib.optionalString (colors ? link) ''
  @-moz-document url("about:home"), url("about:newtab"),
    url-prefix("about:preferences"), url-prefix("about:addons") {
    :root {
      --link-color: ${colors.link} !important;
      --link-color-hover: ${colors.linkHover or colors.link} !important;
      --link-color-active: ${colors.linkHover or colors.link} !important;
      --link-color-visited: ${colors.link} !important;
    }
  }
''
