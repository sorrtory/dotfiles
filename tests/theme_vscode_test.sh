#!/usr/bin/env bash
# VS Code's side of the theme: one local extension contributing a theme called
# "Dotfiles" for every palette, built from the native extension a palette names
# or drawn from the palette when it names none, with overrides reaching it
# without touching the operator's settings file.
set -euo pipefail

REPO_ROOT="$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")/.." && pwd)"
fail() { printf 'FAIL: %s\n' "$1" >&2; exit 1; }
command -v jq >/dev/null || fail 'jq must be on PATH'
command -v node >/dev/null || fail 'node must be on PATH'

# Use the configured editor's grammar and token-color engine, without a GUI.
vscode=$(nix build --impure --no-link --print-out-paths --expr "
  (builtins.getFlake \"$REPO_ROOT\").homeConfigurations.z.config.programs.vscode.package")
vscode_app="$vscode/lib/vscode/resources/app"

# The theme data installed at the fixed path the extension reads.
theme_json() {
  nix build --impure --no-link --print-out-paths --expr "
    let cfg = (builtins.getFlake \"$REPO_ROOT\").homeConfigurations.z.extendModules {
      modules = [ ({ lib, ... }: { dotfiles.theme.name = lib.mkForce \"$1\"; }) ${2-} ];
    };
    in cfg.config.xdg.dataFile.\"dotfiles/theme/vscode.json\".source" ||
    fail "Dotfiles theme data for $1"
}

# Home Manager removes the editor's extension index if this manifest changes.
# Check the actual manifest and link the activation uses across palette switches.
nix eval --impure --expr "
  let
    home = (builtins.getFlake \"$REPO_ROOT\").homeConfigurations.z;
    installation = name:
      let config = (home.extendModules {
        modules = [ ({ lib, ... }: { dotfiles.theme.name = lib.mkForce name; }) ];
      }).config;
      in {
        index = config.home.file.\".vscode/extensions/.extensions-immutable.json\".text;
        extension = toString config.home.file.\".vscode/extensions/dotfiles.dotfiles-theme\".source;
      };
    current = installation \"yoitsu\";
  in assert current == installation \"gruvbox\" && current == installation \"autumn-leaves\"; true
" >/dev/null || fail 'switching palettes changes the VS Code extension installation'

# The repository's settings name the generated theme, permanently, and stay a
# live-editable symlink so the VS Code UI can still write to them.
grep -qF '"workbench.colorTheme": "Dotfiles"' "$REPO_ROOT/configs/vscode/settings.json" ||
  fail 'settings.json does not select the generated theme'
# mkOutOfStoreSymlink makes the store path itself a link to the repository
# file, so what activation installs is a link the editor can write through.
settings_source=$(nix eval --impure --raw --expr "
  ((builtins.getFlake \"$REPO_ROOT\").homeConfigurations.z.config.xdg.configFile.\"Code/User/settings.json\".source)" \
  2>/dev/null) || fail 'settings.json has no source'
[[ $(readlink "$settings_source") == "$REPO_ROOT/configs/vscode/settings.json" ]] ||
  fail "settings.json is not an out-of-store symlink, so the UI could not save it: $settings_source"

# Every extension the editor is given, by the id Home Manager links it under.
mapfile -t ids < <(nix eval --impure --json --expr "
  map (e: e.vscodeExtUniqueId or \"?\")
    (builtins.getFlake \"$REPO_ROOT\").homeConfigurations.z.config.programs.vscode.profiles.default.extensions" \
  2>/dev/null | jq -r '.[]')
for want in dotfiles.dotfiles-theme jdinhlife.gruvbox zhuangtongfa.material-theme; do
  printf '%s\n' "${ids[@]}" | grep -qx "$want" ||
    fail "extensions do not include $want: ${ids[*]}"
done

ext=$(nix build --impure --no-link --print-out-paths --expr "
  let config = (builtins.getFlake \"$REPO_ROOT\").homeConfigurations.z.config;
  in builtins.head (builtins.filter (e: (e.vscodeExtUniqueId or \"\") == \"dotfiles.dotfiles-theme\")
    config.programs.vscode.profiles.default.extensions)")
extension_dir="$ext/share/vscode/extensions/dotfiles.dotfiles-theme"
manifest="$extension_dir/package.json"
[[ $(jq -r '.contributes.themes | length' "$manifest") == 1 ]] ||
  fail 'the extension must contribute exactly one theme'
[[ $(jq -r '.contributes.themes[0].label' "$manifest") == Dotfiles ]] ||
  fail 'the contributed theme is not called Dotfiles'
[[ $(jq -r '.contributes.themes[0].uiTheme' "$manifest") == vs-dark ]] ||
  fail 'the contributed theme is not dark'
theme_path=$(jq -r '.contributes.themes[0].path' "$manifest")
data_dir=$(nix eval --raw "$REPO_ROOT#homeConfigurations.z.config.dotfiles.theme.dataDir")
[[ $(readlink "$extension_dir/$theme_path") == "$data_dir/vscode.json" ]] ||
  fail 'the extension does not read theme data from the activation path'

# Gruvbox uses the native background. Autumn Leaves and Yoitsu use the
# palette's base and generate their syntax colors from it.
declare -A want_background=(
  [gruvbox]='#1d2021'
  [yoitsu]='#222633'
  [autumn-leaves]='#261814'
)

for theme in gruvbox yoitsu autumn-leaves; do
  json=$(theme_json "$theme")

  jq -e . "$json" >/dev/null || fail "$theme: the theme file is not valid JSON"
  [[ $(jq -r '.name' "$json") == Dotfiles ]] ||
    fail "$theme: the theme kept the name it was built from"
  [[ $(jq -r '.type' "$json") == dark ]] || fail "$theme: the theme is not dark"
  [[ $(jq -r '.colors["editor.background"]' "$json") == "${want_background[$theme]}" ]] ||
    fail "$theme: editor.background is $(jq -r '.colors["editor.background"]' "$json"), expected ${want_background[$theme]}"
  [[ $(jq -r '.tokenColors | length' "$json") -gt 20 ]] ||
    fail "$theme: the theme colors almost no syntax"

  # Exercise word and symbolic operators through each built theme's real
  # grammar. Some grammars share a scope between both forms (Ruby/PHP/PS).
  node - "$json" "$vscode_app" "$theme" <<'JS'
const fs = require('node:fs');
const path = require('node:path');
const assert = require('node:assert/strict');
const [themePath, app, themeName] = process.argv.slice(2);
const textmate = require(`${app}/node_modules/vscode-textmate`);
const oniguruma = require(`${app}/node_modules/vscode-oniguruma`);

function colorAt(index, tokens, colorMap) {
  let metadata;
  for (let i = 0; i < tokens.length && tokens[i] <= index; i += 2) metadata = tokens[i + 1];
  return colorMap[(metadata >>> 15) & 0x1ff];
}

const fixtures = [
  ['python', 'if left and right or not other in values and item is other == value + offset: pass', ['and', 'or', 'not', 'in', 'is'], ['==', '+']],
  ['lua', 'if left and right or not other then return value + offset end', ['and', 'or', 'not'], ['+']],
  ['ruby', 'if left and right or not other && value then puts value + offset end', ['and', 'or', 'not'], ['+'], ['&&']],
  ['javascript', 'if (left && right || !other) { typeof value; value instanceof Thing; key in obj; new Thing(); delete obj.key; }', ['typeof', 'instanceof', 'in', 'new', 'delete'], ['&&', '||', '!']],
  ['typescript', 'if (left && right || !other) { typeof value; value instanceof Thing; key in obj; new Thing(); }', ['typeof', 'instanceof', 'in', 'new'], ['&&', '||', '!']],
  ['cpp', 'if (left and right or not other) { auto value = sizeof(item) + offset; }', ['and', 'or', 'not', 'sizeof'], ['+']],
  ['c', 'if (left && right) { int value = sizeof(item) + offset; }', ['sizeof'], ['&&', '+']],
  ['java', 'if (left && right) { boolean value = item instanceof Thing; }', ['instanceof'], ['&&']],
  ['csharp', 'if (left is Thing and not null or Other) { var value = item as Thing; value = left && right; }', ['is', 'and', 'not', 'or', 'as'], ['&&']],
  ['julia', 'if left && right; value isa Thing; item in items; end', ['isa', 'in'], ['&&']],
  ['php', '<?php if ($left and $right or $other xor $value && $another) { echo $value instanceof Thing; $value + 1; }', ['and', 'or', 'xor', 'instanceof'], ['+'], ['&&']],
  ['powershell', 'if ($left -and $right -or -not !$other) { $value -is [string]; $value -band 1; -join $value; $value + 1 }', ['-and', '-or', '-not', '-is', '-band', '-join'], ['+'], ['!']],
  ['perl', 'if ($left and $right or not $other) { print $value + 1; }', ['and', 'or', 'not'], ['+']],
];

(async () => {
  await oniguruma.loadWASM(fs.readFileSync(`${app}/node_modules/vscode-oniguruma/release/onig.wasm`));
  const grammars = new Map();
  const languages = new Map();
  for (const entry of fs.readdirSync(`${app}/extensions`, { withFileTypes: true })) {
    if (!entry.isDirectory()) continue;
    const directory = `${app}/extensions/${entry.name}`;
    if (!fs.existsSync(`${directory}/package.json`)) continue;
    const manifest = JSON.parse(fs.readFileSync(`${directory}/package.json`, 'utf8'));
    for (const grammar of manifest.contributes?.grammars || []) {
      grammars.set(grammar.scopeName, path.resolve(directory, grammar.path));
      if (grammar.language) languages.set(grammar.language, grammar.scopeName);
    }
  }
  const theme = JSON.parse(fs.readFileSync(themePath, 'utf8'));
  const rawTheme = { settings: [
    { settings: { foreground: theme.colors['editor.foreground'], background: theme.colors['editor.background'] } },
    ...theme.tokenColors,
  ] };
  const registryOptions = {
    theme: rawTheme,
    onigLib: Promise.resolve({
      createOnigScanner: patterns => new oniguruma.OnigScanner(patterns),
      createOnigString: value => new oniguruma.OnigString(value),
    }),
    loadGrammar: async scope => {
      const file = grammars.get(scope);
      return file ? textmate.parseRawGrammar(fs.readFileSync(file, 'utf8'), file) : null;
    },
  };
  const registry = new textmate.Registry(registryOptions);
  // Removing our added rule provides the baseline for symbolic operators.
  const original = new textmate.Registry({ ...registryOptions, theme: {
    settings: rawTheme.settings.filter(rule => rule.name !== 'Word operators'),
  } });
  for (const [language, line, words, symbols, sharedSymbols = []] of fixtures) {
    const grammar = await registry.loadGrammar(languages.get(language));
    const { tokens } = grammar.tokenizeLine2(line, textmate.INITIAL);
    const colors = registry.getColorMap();
    const baselineGrammar = await original.loadGrammar(languages.get(language));
    const baselineTokens = baselineGrammar.tokenizeLine2(line, textmate.INITIAL).tokens;
    function foreground(word, encoded = tokens, colorMap = colors) {
      const escaped = word.replace(/[.*+?^${}()|[\]\\]/g, '\\$&');
      const pattern = /[a-z]/i.test(word) ? `(?<![\\w])${escaped}(?![\\w])` : escaped;
      const match = new RegExp(pattern).exec(line);
      assert(match, `${language}: fixture lacks ${word}`);
      return colorAt(match.index, encoded, colorMap);
    }
    for (const word of [...words, ...sharedSymbols]) {
      assert.equal(foreground(word), foreground('if'), `${language}: ${word} must use keyword foreground`);
    }
    for (const symbol of symbols) {
      const expected = foreground(symbol, baselineTokens, original.getColorMap());
      assert.equal(foreground(symbol), expected, `${language}: ${symbol} must retain its original foreground`);
    }
  }
  console.log(`word operators: ${fixtures.length} languages passed`);
  if (themeName === 'yoitsu') {
    const markdown = await registry.loadGrammar(languages.get('markdown'));
    const line = '[services-notes.md](services-notes.md) and <https://example.test/auto>';
    const { tokens } = markdown.tokenizeLine2(line, textmate.INITIAL);
    const colors = registry.getColorMap();
    assert.equal(colorAt(line.indexOf('services-notes.md'), tokens, colors), '#BCA8D0', 'Markdown link label');
    assert.equal(colorAt(line.lastIndexOf('services-notes.md'), tokens, colors), '#96A2B7', 'Markdown link destination');
    assert.equal(colorAt(line.indexOf('https://'), tokens, colors), '#96A2B7', 'Markdown autolink destination');
    assert.equal(theme.colors['textLink.foreground'], '#bca8d0');
    assert.equal(theme.colors['textLink.activeForeground'], '#dbc8e9');
    assert.equal(theme.colors['editor.selectionBackground'], '#3b4d70');
    assert.equal(theme.colors['editor.inactiveSelectionBackground'], '#313c55');
  }
})().catch(error => { console.error(error); process.exitCode = 1; });
JS
done

# An operator override reaches the editor through the theme the extension
# contributes, so nothing has to rewrite settings.json to carry it. A native
# theme is the harder case: the override has to win over the value the
# upstream extension shipped.
override='{ dotfiles.theme.overrides.vscode.colorCustomizations = { "editor.background" = "#123456"; }; }'
json=$(theme_json gruvbox "$override")
[[ $(jq -r '.colors["editor.background"]' "$json") == '#123456' ]] ||
  fail 'an override does not reach the theme built from a native extension'

json=$(theme_json autumn-leaves "$override")
[[ $(jq -r '.colors["editor.background"]' "$json") == '#123456' ]] ||
  fail 'an override does not reach the generated theme'

# A role remap follows the theme when it is generated from the palette.
remap='{ dotfiles.theme.overrides.vscode = r: { base = r.mantle; }; }'
json=$(theme_json autumn-leaves "$remap")
[[ $(jq -r '.colors["editor.background"]' "$json") == '#1c1210' ]] ||
  fail 'a role remap does not reach the generated theme'
json=$(theme_json yoitsu "$remap")
jq -e '
  .colors["editor.background"] == "#221e24" and
  .colors["gitDecoration.ignoredResourceForeground"] == "#7787a0" and
  .colors["gitDecoration.untrackedResourceForeground"] == "#d7ac8e" and
  .colors["gitDecoration.addedResourceForeground"] == "#a4c7b2" and
  .colors["gitDecoration.stageModifiedResourceForeground"] == "#a4c7b2" and
  .colors["gitDecoration.modifiedResourceForeground"] == "#6ebbf7" and
  any(.tokenColors[]; (.scope | type) == "array" and (.scope | index("string")) and .settings.foreground == "#d7ac8e")
' "$json" >/dev/null || fail 'Yoitsu workbench or syntax does not follow the palette'

printf 'theme VS Code tests passed\n'
