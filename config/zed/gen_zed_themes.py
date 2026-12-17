#!/usr/bin/env python3
"""Build a Zed theme family from the dotfiles themes, so Zed matches nvim and kitty.

Syntax colours come from the frozen nvim schemes (config/nvim/colors/<name>.lua);
UI colours from config/themes/<name>/{vicinae.toml,kitty.conf}. Themes without a
frozen nvim scheme (midnightvoid uses the Bearded plugin) are skipped.

Usage: gen_zed_themes.py [--check] [OUT]
  OUT      default config/zed/themes/dotfiles.json beside this script
  --check  write nothing; exit 1 if OUT is missing or differs from a fresh build
"""

import argparse
import json
import re
import sys
import tomllib
from pathlib import Path

DOT = Path(__file__).resolve().parent.parent  # the repo's config/ directory
DEFAULT_OUT = Path(__file__).resolve().parent / "themes/dotfiles.json"
# kitty runs at background_opacity 0.96; Zed blurs what shows through.
BG_ALPHA = "f5"

HL = re.compile(r"^h\(0, '([^']+)', \{(.*)\}\)$")
KV = re.compile(r"(\w+) = (?:'([^']*)'|\"([^\"]*)\"|(true|false))")


def parse_lua(path: Path) -> dict[str, dict]:
    groups: dict[str, dict] = {}
    for line in path.read_text().splitlines():
        m = HL.match(line.strip())
        if not m:
            continue
        attrs = {}
        for k, s1, s2, b in KV.findall(m.group(2)):
            attrs[k] = (b == "true") if b else (s1 or s2)
        groups[m.group(1)] = attrs
    return groups


def resolve(groups: dict[str, dict], name: str, depth: int = 0) -> dict:
    g = groups.get(name)
    if g is None or depth > 10:
        # nvim falls back from @a.b.c to @a.b to @a
        if name.startswith("@") and "." in name:
            return resolve(groups, name.rsplit(".", 1)[0], depth + 1)
        return {}
    if "link" in g:
        return resolve(groups, g["link"], depth + 1)
    return g


def kitty_colors(path: Path) -> dict[str, str]:
    out = {}
    for line in path.read_text().splitlines():
        parts = line.split()
        if len(parts) >= 2 and not line.startswith("#"):
            out[parts[0]] = parts[1]
    return out


# Zed syntax key -> nvim groups, first one with a colour wins.
SYNTAX = {
    "attribute": ["@attribute"],
    "boolean": ["@boolean"],
    "comment": ["@comment"],
    "comment.doc": ["@comment.documentation", "@comment"],
    "constant": ["@constant"],
    "constant.builtin": ["@constant.builtin"],
    "constructor": ["@constructor"],
    "diff.delta": ["@diff.delta", "Changed"],
    "diff.minus": ["@diff.minus", "Removed"],
    "diff.plus": ["@diff.plus", "Added"],
    "embedded": ["Normal"],
    "emphasis": ["@markup.italic"],
    "emphasis.strong": ["@markup.strong"],
    "enum": ["@type"],
    "function": ["@function"],
    "function.builtin": ["@function.builtin"],
    "function.method": ["@function.method", "@function"],
    "keyword": ["@keyword"],
    # Zed's grammars split keywords three ways (javascript/highlights.scm):
    # const/let/function/class, export/import/from, and control flow with await.
    # nvim colours const/let as @keyword and if/return/await by their own groups.
    "keyword.declaration": ["@keyword"],
    "keyword.import": ["@keyword.import", "@keyword"],
    "keyword.control": [
        "@keyword.conditional",
        "@keyword.return",
        "@keyword.repeat",
        "@keyword",
    ],
    "label": ["@label"],
    "link_text": ["@markup.link.label", "@markup.link"],
    "link_uri": ["@markup.link.url", "@markup.link"],
    # The Git Commit grammar tags the subject line with nvim's capture name.
    "markup.heading": ["@markup.heading"],
    "namespace": ["@module"],
    "number": ["@number"],
    "operator": ["@operator"],
    # The Lua and SQL extension grammars tag parameters with the bare name.
    "parameter": ["@variable.parameter"],
    "preproc": ["PreProc"],
    "property": ["@property"],
    "punctuation": ["@punctuation"],
    "punctuation.bracket": ["@punctuation.bracket"],
    "punctuation.delimiter": ["@punctuation.delimiter"],
    "punctuation.list_marker": ["@markup.list"],
    "punctuation.special": ["@punctuation.special"],
    # As nvim-treesitter's css query colours them: class @type, id @constant,
    # pseudo-class and pseudo-element @attribute.
    "selector.class": ["@type"],
    "selector.id": ["@constant"],
    "selector.pseudo": ["@attribute"],
    "string": ["@string"],
    "string.escape": ["@string.escape"],
    "string.regex": ["@string.regexp"],
    "string.special": ["@string.special"],
    "string.special.symbol": ["@string.special.symbol", "@string.special"],
    "tag": ["@tag"],
    "tag.attribute": ["@tag.attribute"],
    "text.literal": ["@markup.raw"],
    "title": ["@markup.heading"],
    "type": ["@type"],
    "type.builtin": ["@type.builtin"],
    "typeParameter": ["@type"],
    "variable": ["@variable"],
    "variable.member": ["@variable.member"],
    "variable.parameter": ["@variable.parameter"],
    "variable.special": ["@variable.builtin"],
    "variant": ["@constant"],
    "enumMember": ["@constant"],
    "decorator": ["@attribute"],
    "hint": ["LspInlayHint", "Comment"],
}


def pick(groups, names, key="fg"):
    for n in names:
        v = resolve(groups, n).get(key)
        if v:
            return v, resolve(groups, n)
    return None, {}


def build(name: str) -> dict | None:
    """Theme named like the theme command and nvim's colours, or None without a frozen scheme."""
    lua = DOT / "nvim/colors" / f"{name}.lua"
    tdir = DOT / "themes" / name
    if not lua.exists():
        return None
    g = parse_lua(lua)
    vic = tomllib.loads((tdir / "vicinae.toml").read_text())
    k = kitty_colors(tdir / "kitty.conf")
    c = vic["colors"]
    core, text, acc = c["core"], c["text"], c["accents"]
    light = vic["meta"]["variant"] == "light"
    bg, fg = core["background"], core["foreground"]
    panel = core["secondary_background"]
    border = core["border"]
    sel_bg = text["selection"]["background"]
    hl = lambda n, key="fg", default=None: resolve(g, n).get(key) or default

    syntax = {}
    for zkey, names in SYNTAX.items():
        color, attrs = pick(g, names)
        if not color:
            continue
        entry: dict = {"color": color}
        if attrs.get("italic"):
            entry["font_style"] = "italic"
        if attrs.get("bold"):
            entry["font_weight"] = 700
        syntax[zkey] = entry

    ansi = ["black", "red", "green", "yellow", "blue", "magenta", "cyan", "white"]
    term = {
        "terminal.background": bg + "00",
        "terminal.foreground": fg,
        "terminal.bright_foreground": k.get("color15", fg),
        "terminal.dim_foreground": text["muted"],
    }
    for i, a in enumerate(ansi):
        term[f"terminal.ansi.{a}"] = k.get(f"color{i}")
        term[f"terminal.ansi.bright_{a}"] = k.get(f"color{i + 8}")
        term[f"terminal.ansi.dim_{a}"] = k.get(f"color{i}")

    err, warn = hl("DiagnosticError"), hl("DiagnosticWarn")
    info, hint = hl("DiagnosticInfo"), hl("DiagnosticHint")
    ok = hl("DiagnosticOk", default=acc["green"])
    added = hl("GitSignsAdd", default=acc["green"])
    changed = hl("GitSignsChange", default=acc["yellow"])
    removed = hl("GitSignsDelete", default=acc["red"])
    cursor = k.get("cursor", acc["yellow"])
    hover = c["list"]["item"]["selection"]["secondary_background"]
    active = c["list"]["item"]["selection"]["background"]

    style = {
        "background.appearance": "opaque" if light else "blurred",
        "background": bg + BG_ALPHA,
        "border": border,
        "border.variant": k.get("inactive_border_color", border),
        "border.focused": c["input"]["border_focus"],
        "border.selected": cursor,
        "border.transparent": "#00000000",
        "border.disabled": border,
        "elevated_surface.background": hl("NormalFloat", "bg", panel),
        "surface.background": panel + BG_ALPHA,
        "element.background": panel,
        "element.hover": hover,
        "element.active": active,
        "element.selected": active,
        "element.disabled": panel,
        "ghost_element.background": "#00000000",
        "ghost_element.hover": hover,
        "ghost_element.active": active,
        "ghost_element.selected": active,
        "ghost_element.disabled": "#00000000",
        "drop_target.background": sel_bg,
        "text": fg,
        "text.muted": text["muted"],
        "text.placeholder": text["placeholder"],
        "text.disabled": text["placeholder"],
        "text.accent": core["accent"],
        "icon": fg,
        "icon.muted": text["muted"],
        "icon.disabled": text["placeholder"],
        "icon.placeholder": text["placeholder"],
        "icon.accent": core["accent"],
        "status_bar.background": panel + BG_ALPHA,
        "title_bar.background": panel + BG_ALPHA,
        "title_bar.inactive_background": panel + BG_ALPHA,
        "toolbar.background": bg + "00",
        "tab_bar.background": k.get("tab_bar_background", panel) + BG_ALPHA,
        "tab.inactive_background": k.get("inactive_tab_background", panel) + "00",
        "tab.active_background": k.get("active_tab_background", bg),
        "search.match_background": (hl("Search", "bg") or sel_bg) + "80",
        "panel.background": panel + BG_ALPHA,
        "panel.focused_border": cursor,
        "pane.focused_border": cursor,
        "pane_group.border": k.get("inactive_border_color", border),
        "scrollbar.thumb.background": text["muted"] + "40",
        "scrollbar.thumb.hover_background": text["muted"] + "80",
        "scrollbar.thumb.border": "#00000000",
        "scrollbar.track.background": "#00000000",
        "scrollbar.track.border": "#00000000",
        "editor.foreground": fg,
        "editor.background": bg + "00",
        "editor.gutter.background": bg + "00",
        "editor.subheader.background": panel,
        "editor.active_line.background": hl("CursorLine", "bg", hover),
        "editor.highlighted_line.background": hl("CursorLine", "bg", hover),
        "editor.line_number": hl("LineNr", default=text["muted"]),
        "editor.active_line_number": hl("CursorLineNr", default=fg),
        "editor.invisible": hl(
            "Whitespace", default=hl("NonText", default=text["muted"])
        ),
        "editor.wrap_guide": border,
        "editor.active_wrap_guide": border,
        # nvim draws every level with 'listchars' leadmultispace (Whitespace) and
        # the cursor's scope with mini.indentscope (MiniIndentscopeSymbol, a
        # default link to Delimiter).
        "editor.indent_guide": hl(
            "Whitespace", default=hl("NonText", default=text["muted"])
        ),
        "editor.indent_guide_active": hl(
            "MiniIndentscopeSymbol", default=hl("Delimiter", default=text["muted"])
        ),
        "editor.document_highlight.read_background": hl(
            "LspReferenceText", "bg", sel_bg
        ),
        "editor.document_highlight.write_background": hl(
            "LspReferenceWrite", "bg", sel_bg
        ),
        # nvim marks the pair under the cursor with MatchParen's bold foreground;
        # Zed can only tint the background, so it takes that foreground, translucent.
        "editor.document_highlight.bracket_background": (
            hl("MatchParen", default=sel_bg) + "59"
        ),
        "link_text.hover": text["links"]["default"],
        "conflict": changed,
        "created": added,
        "modified": changed,
        "deleted": removed,
        "renamed": acc["magenta"],
        "hidden": text["muted"],
        "ignored": text["muted"],
        "error": err,
        "warning": warn,
        "info": info,
        "hint": hint,
        "success": ok,
        "predictive": text["placeholder"],
        "unreachable": text["muted"],
        "error.background": hl("DiffDelete", "bg", panel),
        "warning.background": panel,
        "info.background": panel,
        "hint.background": panel,
        "created.background": hl("DiffAdd", "bg", panel),
        "modified.background": hl("DiffChange", "bg", panel),
        "deleted.background": hl("DiffDelete", "bg", panel),
        "error.border": err,
        "warning.border": warn,
        "info.border": info,
        "hint.border": hint,
        **term,
        "players": [
            {
                "cursor": cursor,
                "background": cursor,
                "selection": hl("Visual", "bg", sel_bg),
            }
        ]
        + [
            {"cursor": acc[a], "background": acc[a], "selection": acc[a] + "3d"}
            for a in ("blue", "magenta", "green", "red", "cyan")
        ],
        # colorize_brackets cycles these by depth, as rainbow-delimiters cycles
        # BracketPair1..6 in nvim (config/nvim/lua/config/rainbow.lua).
        "accents": [hl(f"BracketPair{i}") for i in range(1, 7) if hl(f"BracketPair{i}")]
        or [acc[a] for a in ("yellow", "magenta", "blue", "cyan", "green", "red")],
        "syntax": syntax,
    }
    style = {key: v for key, v in style.items() if v is not None}
    return {"name": name, "appearance": "light" if light else "dark", "style": style}


def build_all() -> list[dict]:
    themes = []
    for kc in sorted((DOT / "themes").glob("*/kitty.conf")):
        name = kc.parent.name
        if name == "current" or kc.parent.is_symlink():
            continue
        t = build(name)
        if t:
            themes.append(t)
    return themes


def render(themes: list[dict]) -> str:
    return (
        json.dumps(
            {
                "$schema": "https://zed.dev/schema/themes/v0.2.0.json",
                "name": "Dotfiles",
                "author": "generated from config/themes",
                "themes": themes,
            },
            indent=2,
        )
        + "\n"
    )


def stale_names(themes: list[dict], out: Path) -> list[str]:
    """Names of themes whose checked-in entry differs from a fresh build (all if unparseable)."""
    try:
        have = {t["name"]: t for t in json.loads(out.read_text())["themes"]}
    except (ValueError, KeyError, TypeError):
        return [t["name"] for t in themes]
    names = [t["name"] for t in themes if have.pop(t["name"], None) != t]
    return names + sorted(have)


def main() -> int:
    ap = argparse.ArgumentParser(
        description="Generate the Zed theme family from dotfiles themes."
    )
    ap.add_argument("out", nargs="?", type=Path, default=DEFAULT_OUT)
    ap.add_argument(
        "--check", action="store_true", help="verify OUT is current; write nothing"
    )
    args = ap.parse_args()
    out: Path = args.out
    themes = build_all()
    text = render(themes)
    names = ", ".join(t["name"] for t in themes)
    if args.check:
        regen = f"python3 {Path(__file__).resolve()}" + (
            "" if out == DEFAULT_OUT else f" {out}"
        )
        if not out.is_file():
            print(f"FAIL: {out} is missing. Regenerate: {regen}", file=sys.stderr)
            return 1
        if out.read_text() != text:
            stale = ", ".join(stale_names(themes, out)) or "formatting only"
            print(
                f"FAIL: {out} is stale (differs: {stale}). Regenerate: {regen}",
                file=sys.stderr,
            )
            return 1
        print(f"ok: {out} is current, {len(themes)} themes: {names}")
        return 0
    out.parent.mkdir(parents=True, exist_ok=True)
    out.write_text(text)
    print(f"wrote {len(themes)} themes to {out}: {names}")
    return 0


if __name__ == "__main__":
    sys.exit(main())
