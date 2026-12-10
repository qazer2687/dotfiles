# Chicago95 asset provenance

All assets are byte-exact copies from the Chicago95 theme (no recreations).

- Repository: https://github.com/grassmunk/Chicago95
- Pinned revision: `5da19b8b1e2a886ebf6628403023d5fac3ee` (master, cloned 2026-12-10)

| Vendored file | Source path in repo | sha256 (source) | Notes |
|---|---|---|---|
| `start-button.png` | `Theme/Chicago95/misc/GTK2_start_buttons/windows_32px.png` | `978ecfd76b7e289c5c9c64184187b26bacc7c13ac73ed172e222f61899fc875b` | 69x27 Win95 Start button (flag + "Start" label baked in, raised bevel) |
| `dither-2x2.png` | `Theme/Chicago95/gtk-2.0/panel/panel-button-active.png` (2x2 crop at +4+4) | source: `de60e9fe800bcd1ca45ad7443e9ecb5066543e29b2b417ea2d2322762e8f6f62` | Exact 1px `#c0c0c0`/`#ffffff` checkerboard from the active taskbar button face |

Related exact-value sources (not vendored, values copied into config/CSS):

- `Theme/Chicago95/gtk-3.0/gtk.css` — Win95 system palette (`@define-color` block,
  literal "Windows Theme:" comments): face `#c0c0c0`, shadow `#808080`,
  highlight `#ffffff`, buttonlight `#ffffff`, buttonhilight `#dfdfdf`,
  buttonshadow `#808080`, buttondkshadow `#000000`, activetitle `#000080`,
  inactivetitle `#808080`, titletext `#ffffff`, inactivetitletext `#c0c0c0`.
- `Theme/Chicago95/gtk-3.0/gtk-buttons.css` — raised/pressed bevel recipe
  (1px border + inset box-shadows).
- `Theme/Chicago95/gtk-2.0/panel/panel-bg.png` — taskbar background edges:
  top/left `#ffffff`, right/bottom `#000000` with inner `#808080`.
- `Theme/Chicago95/gtk-2.0/panel/panel-button.png` / `panel-button-active.png` —
  taskbar button bevel; active face dither.
- `Theme/Chicago95/gtk-3.0/buttons/window_button_normal.png` (18x18, 16x14 content)
  and `window_button_pressed.png` — title-bar button sprite:
  raised = W top/left, L `#dfdfdf` inner top/left, S `#808080` inner right/bottom,
  K `#000000` right/bottom; pressed = exact mirror.
- `Theme/Chicago95/gtk-3.0/buttons/{close,maximize,minimize}_normal.png` —
  glyph pixel maps (X rows 3-9 cols 4-11; maximize square rows 2-10 cols 3-11
  with 2px top bar; minimize underscore rows 9-10 cols 4-9), drawn by
  hyprbars patch 0003.
- `Theme/Chicago95/cinnamon/frame/frame.png` — sunken inset recipe:
  outer `#808080` top/left + `#ffffff` right/bottom, inner `#000000` top/left
  + `#dfdfdf` right/bottom.
- `Theme/Chicago95/cinnamon/cinnamon.css` — `.window-caption` padding 6px 8px,
  9pt bold; `.window-border` border 0px.
- `Theme/Chicago95/cinnamon/background-assets/bg-2.png` — focused caption is
  flat `#000080` (3832/4096 px) with a 1px `#a0a0a0` ring (window edge spec).