# Agate design system

This file holds Agate's interface rules, on Mac and on iPhone. **Anyone, person or AI, who touches the interface reads it before writing code**, and follows every rule below. When in doubt, this file wins over habit; if a rule has to change, change it here first.

The brand (the écrin icon, the eight colors and their tones, type, and use outside the app) is in [BRAND.md](BRAND.md). This file applies it to the interface.

The rules also live in the code:

| | Mac | iPhone |
| --- | --- | --- |
| Tokens (colors, radii, sizes, fonts) | `App/Agate/Theme.swift` | `App/AgateMobile/Theme.swift` |
| Shared components | `App/Agate/Views/Components.swift` | `App/AgateMobile/Views/Components.swift` |
| Accent, Boring Mode and app icon | `App/Shared/AccentChoice.swift`, `App/Shared/PageTint.swift`, `App/Shared/AppIconChoice.swift`, `App/Agate/Appearance.swift` | the same shared files, `App/AgateMobile/Appearance.swift` |
| Screenshots to check | `App/Agate/SnapshotMode.swift` | `App/AgateMobile/SnapshotMode.swift` |

## The spirit

- **The system first.** Agate follows macOS 26 and iOS 26: window, sidebar, toolbars, menus, confirmations, settings sheets and popovers are the system's, with Liquid Glass, the accent color and the user's settings. We only draw what the system doesn't provide: the views (list, cards, table), cards, tiles, chips and the floating windows, on the system's glass.
- **Flat and calm.** Gray surfaces with no border or shadow, little color, one way to do each thing.
- **The same product on both devices.** A rule applies to the Mac and the iPhone; only sizes change. The same screen has the same sections, in the same order, with the same words.

## Where the design is going

Home is the reference: depth instead of flat gray, glass capsules for tabs, cards that lift. The rest of the app is being brought to it in steps. Until a step lands, the rules below stay in force for the screens it hasn't reached. Each step updates this file as it lands.

**Decided targets, to apply step by step:**

1. **One neutral scale, the same values on Mac and iPhone**, in `App/Shared/Palette.swift`, replacing every hand-written gray (`.secondary`, `.primary.opacity(x)`, `Color(white:)`, system fills in views):

   | Token | Role | Light | Dark |
   | --- | --- | --- | --- |
   | `ink` | Main text | black 88% | white 92% |
   | `inkSecondary` | Secondary text, icons | black 58% (5.3:1 on white) | white 60% |
   | `inkTertiary` | Group titles, hours and details at a row's end, placeholders, chevrons, disabled; never a sentence to be read | black 40% | white 40% |
   | `surface` | Cards, groups | black 5% | white 8% |
   | `surfaceStrong` | Fields, fills, hover | black 8% | white 12% |
   | `line` | Separators, grid lines | black 12% | white 16% |
   | `chosen` | Chosen option | white, with `line` and a short shadow | white 18% |

2. **Contrast**: text passes 4.5:1, a control or a choice's state 3:1, in light, dark, Boring Mode and tinted. The chosen option of a capsule stands out by elevation (white, a short shadow, a `line` edge, as iOS's segmented control), never by a lighter gray alone: today it is 1.10:1 in Boring Mode and 1.04:1 tinted. Text and links in the accent take `accentInk` in light mode: the core tone of the color's icon from [BRAND.md](BRAND.md) (`AccentChoice.iconCore`, Apricot `#B73701`, 5.9:1 to 9.4:1 on white, Honey's at 4.2:1); in dark mode the accent itself (4.5:1 to 9.3:1 on black).
3. **Elevation**: the cards of the views (Cards, a board) and Home's favorite folders carry no shadow: they stand on their soft fill, and under the pointer grow a little. Groups of rows, fields and fills stay flat.
4. **Radii**: `cardRadius` 14 on both devices (the wall's), `smallRadius` 8 shared.
5. **Motion** (done): four named motions, built around the slide a note opens with, and Home's spring as `Theme.motion`; the folders keep `FolderMetrics.spring`. See "Motion" below.
6. **Options**: on Mac, a panel (`OptionsInspector`). On iPhone, the system's own menus (`OptionsMenus`), as the vault's: Home's and a base's under their round button, a view's under its tab held. They open and close as iOS does it, with no motion of Agate's. What a menu can't hold, a value to type or lines to move, opens in a sheet (`OptionsSheet`).

## The six rules

1. **Cards are gray and flat.** Cards, groups of rows and tiles take `Theme.card`: no border, no shadow, no glass. On iPhone, `.cardBackground()` does it.
2. **Glass only on what floats.** Liquid Glass is kept for what passes over the content: toolbars, the view tabs, the header's round buttons, menus (Options, the vault switcher, the lists of the chat and of Settings › AI), the chat's card with its field, pills and round buttons, the search field, the conflict banner, the selection bar, the "/" menu, ⌘K, the floating windows (a name's capsule, a panel such as Import Notes), the vault bar, and on iPhone the bar, the bar above the editor's keyboard, the search row and what it suggests. Glass is never tinted with the accent: its buttons and bars keep the system's color. **One intended exception**: Home's folders (`FavoriteFolderArt`), whose glass is tinted with the accent. Don't add another until "Where the design is going" names it.
3. **The accent only to act or to choose.** The accent color (`Theme.accent`, Ink unless another is picked in Settings) is for the default button, the outline of a choice, a link, a switch, a checked box. Icons stay gray (`Theme.secondaryText`), in the chat too, stars take the text color; the symbol of an iPhone's round glass button takes the text color, as iOS's. A row that performs an action has a black title and a gray icon, not the accent. The accent is set on each control that takes it (`.accentTint()`), never on a window's root, which would tint every glass button.
4. **One way to show what is chosen, per kind of element.**
   - A chosen card or tile: an outline in the accent, `choiceOutline(isChosen)`.
   - A segmented choice (a few options side by side): a gray capsule, the chosen option on a lighter capsule that slides, `CapsulePicker`: for a setting in a panel. A row of the iPhone's Settings opens a menu instead, its value in gray on the right. On iPhone, what changes the notes a page shows is always the same bar, `TabStrip`: a base's views, the kinds of recent notes, Home's collections, symbols or emoji in the icon picker, the bases or folders of an import. Never pills of another kind.
   - A choice in a list (iPhone): a checkmark on the right, as in iOS.
   - Mac only: an open content row takes a light fill of the accent (`Theme.accentFill`), the selected row of the sidebar the flat gray of `Theme.hover`, and whatever is under the pointer the same gray, fainter. A row's highlight is always a rounded rectangle at `controlRadius` (`Theme.rowShape`), never a capsule; in the lists of the chat and of Settings › AI, concentric to their panel (`GlassRows`): the selected base in the sidebar, the chosen line of ⌘K and of the "/" menu, a panel's row under the pointer or dragged, a row lit by a drop. In the Options and Views panels, a control reached with Tab takes the same gray as under the pointer, not macOS's focus ring, which macOS draws in its own gray (`.focusEffectDisabled()` on the panel).
   - Mac only: a focus ring, or that gray, shows only once Tab or ⇧Tab has moved the focus, as a browser's `:focus-visible`, and a click hides it again. Never on the control a window, a floating window, a sheet or Settings opens on, nor around a clicked field: the focus is there, unringed (`KeyboardFocus`). Each window's, sheet's and hosting view's root takes `.keyboardFocusRings()`, which a hosting view of its own does not inherit; an AppKit field of Agate's follows it with `KeyboardFocus.shared.follow(_:)`.
   - On both devices, the place where a dragged note, base or file will land takes `Theme.accentFill`. On iPhone, a drop moves without a green "+" (`MoveDrop`).
5. **Few radii, always continuous.** Only the Theme's radii (table below) and the capsule, always with `style: .continuous`.
6. **Fields, buttons and boxes.**
   - A text field is gray with no border: `.textFieldStyle(.gray)`. In the content (a cell, a title), in-place editing has no background.
   - The default button is the system's, in the accent: `.buttonStyle(.borderedProminent)` with `.accentTint()`, even in a small popover's Done: a button left in the default style with `.defaultAction` is drawn by macOS in its nearest color, not the accent. A graphical date picker takes `.accentTint()` too. A full-width action on iPhone uses `PrimaryCapsuleButtonStyle` (in the accent) or `SecondaryCapsuleButtonStyle` (gray).
   - A checkbox is square: `CheckBox`, or `.toggleStyle(.box)` for a `Toggle`. It is round only in the List's lines, on both devices.
   - Switches take the chosen accent: `.toggleStyle(.switch)` with `.switchTint()` on Mac, `.toggleStyle(.accentSwitch)` on iPhone, set on the app's root and again on each sheet's root, which doesn't inherit it.

## Tokens

Never write a color, a radius, a font size or a duration by hand: take the Theme's token. If one is missing, add it to the Theme with a comment saying where it is used, then add it here.

### Colors

All are semantic colors: they follow light or dark mode, increased contrast and the accent color.

| Token | Role |
| --- | --- |
| `Theme.page` | The background of the page and of notes. White in light mode, **black** in dark mode, on both devices. Out of Boring Mode, tinted with the accent (`PageTint`): 10% into white or black for the eight colors, or 4% soft paper `#F5F5F5` in light mode and 8% matte charcoal `#141414` in dark mode for Ink. |
| `Theme.card` | Cards, groups, tiles: a soft gray, darker than the page in light mode, lighter in dark mode. |
| `Theme.fill` | Quiet fills: fields, icon wells, small pills, kanban columns. |
| `Theme.chosen` | The chosen option of a segmented choice, the tab in front and the open view: pure white in light mode (in and out of Boring Mode, `PageTint.chosenAmount = 0`), light gray in dark mode (translucent, taking the tint on its own). |
| `Theme.border` | Lines between rows and columns. On iPhone, `Theme.hairline` thick (0.5 pt). |
| `Theme.secondaryText` | Secondary text, and every icon. |
| `Theme.tertiaryText` | Fainter: a group's title (`SectionTitle`), an hour or a detail at a row's end, placeholders, chevrons, what is disabled. Never a sentence to be read: it is under 4.5:1. |
| `Theme.star`, `Theme.emptyStar` | Given stars (text color) and empty ones (light gray). |
| `Theme.accent` | The accent picked in Settings, Ink by default: to act or to choose, nothing else (rule 3). For Ink, black in light mode and white in dark mode. |
| `Theme.onAccent` | Ink drawn on top of an accent-filled surface (buttons, arrows, checkmarks): white on the eight colors and Ink in light mode, black on Ink in dark mode. |
| `Theme.switchTint` | Tint of system switches whose thumb stays white: the accent color, or mid-gray (`#636366`) for Ink in dark mode. On iPhone, `.accentSwitch` draws Ink's in dark mode white with a black knob instead. |
| `Theme.highlight` | The soft honey background of `==highlighted==` text in a note: `#FFCC73`, at 38% in light mode, 32% in dark mode. |
| `Theme.accentFill` | The light accent of the place where a dragged item will land; on Mac, also the open row (15%, or 18% for Ink in dark mode). |
| Mac: `Theme.hover`, `Theme.gridLine`, `Theme.well`, `Theme.raised` | Hover, table lines, the views' background, the label that follows a dragged note. |

The 9 accent choices (`AccentChoice`) are those of [BRAND.md](BRAND.md): eight colors sharing the same lightness (2.8:1 to 3.3:1 on white, 6.3:1 to 7.5:1 on black, so one value serves light and dark mode; Honey is lighter by choice at 2.6:1 on white, 8.0:1 on black), plus **Ink**, which adapts to black in light mode and white in dark mode (21:1).

| Accent | Value | Replaces |
| --- | --- | --- |
| Apricot | `#FF5A1F` | orange |
| Coral | `#EE412F` | red |
| Rose | `#E93D9A` | pink |
| Lilac | `#8B4CF6` | purple |
| Sky | `#2F7BFF` | blue |
| Mint | `#18A957` | green |
| Honey | `#E0A100` | yellow |
| Ash | `#A88779` | graphite |
| Ink, default | `#000000` (light) / `#FFFFFF` (dark) | monochrome |

Each takes the place of one of the system's colors and keeps its saved value, so a color picked in an earlier version stays picked. On Mac, what the app draws and SwiftUI's controls take the exact value, selected text included. What macOS draws itself (the highlight of every menu, the menu bar's, a context menu, the vault switcher, a focused field's ring) keeps the Mac's own accent, as in every other app: Agate never changes it.

The colors of tags and choices come from `BaseColor` (`App/Shared/BaseColor.swift`, shared by both apps): the eight colors above, at the same values, plus Lagoon `#29A9AF`, a ninth color for labels only, since nine colors are offered. The menus and pickers show the colors' names. They are labels, not actions, and stay apart from the accent: a tag keeps its color whatever accent is picked. A base, a view and a vault have an icon and no color. Each keeps the raw value of the system color it replaces (`blue` is Sky, `teal` Lagoon, `gray` Ash…), so the colors saved in `vault.json` stay picked. A tag or a Select value shows as a `TagChip`: a light fill of its color, the text in a deeper shade of the same color. Never use the system's `.blue`, `.green`… for a tag or a status: take `BaseColor`, for example `BaseColor.green` (Mint) for the check of a finished import.

### Radii

| | Mac | iPhone |
| --- | --- | --- |
| Small | `cellRadius` 4: in a cell, a box | `smallRadius` 8: a cover in a row, a picture among search results, a chip |
| Control | `controlRadius` 8: fields, icon wells, a row's highlight (selected, under the pointer, dragged, lit by a drop) | — |
| Card | `cardRadius` 14: cards, tiles, choices, settings groups | `cardRadius` 14: cards, tiles, choices, fields |
| Cover | `coverRadius` 8: a cover inside a card, inset 8 (a concentric 6 reads too sharp) | `coverRadius` 8, the same |
| Block | `blockRadius` 16: Home blocks, the welcome card, the drop zone, the outline of a chosen app icon | `blockRadius` 16: a note's properties, welcome choices, the outline of a chosen app icon |
| Menu | `GlassRows.radius` 18: every menu of Agate's own on glass, as Options, the vault switcher, "/" and the chat's lists; 24 with a search on top (`searchRadius`), as the models | `GlassRows.radius` 24, 30 with a search on top |
| Panel | `panelRadius` 22: the glass of a floating window (`floatingPanel`); 24 for ⌘K and the chat's card (`ChatPanel.radius`) | — |
| Group | — | `groupRadius` 20: groups of rows (bases, recent notes) |
| Capsule | Pills, chips, a file's badge, segmented choices, tabs | Pills, chips, a file's badge, segmented choices, tabs, a collection lit by a drop |

### Sizes

| | Mac | iPhone |
| --- | --- | --- |
| Margin | `wellPadding` 16 in the views | `margin` 16 from the screen's edge |
| Home's column | `homeWidth` 880, at most | — |
| Controls | `smallControlHeight` 22, `controlHeight` 28 | `buttonSize` 44 (round buttons, tabs, fields), `barMargin` 16 and `barSpacing` 12 (Home's buttons, where the system puts a toolbar's), `pillHeight` 28 |
| Checkbox | `boxSize` 14 | `boxSize` 18 |

### Text

- **Only the system's text styles** (`.body`, `.subheadline`, `.footnote`, `.caption`…), with `.weight()` for weight and `.monospacedDigit()` for aligned numbers. Never `.system(size:)` on iPhone, except for the exceptions listed in "Text size".
- **One exception, on Mac**: the chat, which is read at length, is half a point larger than the app: `Theme.chat` 13.5, `Theme.chatSmall` 12 for what is said beside it, `Theme.chatControl` 13 on its pills. On iPhone the three are text styles. Menus keep the app's sizes, the chat's too: `Theme.body` for a row (`GlassRows.font`), `Theme.small` for its detail.
- Shared tokens: `Theme.pageTitle` (large bold title), `Theme.body`, `Theme.bodyMedium`, `Theme.small`, `Theme.sectionTitle`.
- **Group title**: `SectionTitle("Today")`, small, semibold, in the faint gray (`Theme.tertiaryText`), **never uppercase** (no `.textCase(.uppercase)`): the same over the rows of a panel, of ⌘K, of a search and of the chat's lists (`glassMenuTitle`).

### Motion

Four motions, the same numbers on Mac and iPhone, all in the Theme. No other curve or duration is written in a view; AppKit and UIKit code takes the same numbers (`Theme.slideDuration`, `slideTiming`, `motionResponse`, `quickDuration`…).

| Token | Curve | For |
| --- | --- | --- |
| `Theme.slide` | 0.22 s, cubic (0.27, 0.75, 0.22, 1): fast, then slowing to rest, no bounce | What comes in from the side: a note opening over the page (from 46 points to the right, `slideDistance`, fading in, the page under it stepping 22 points aside, `slideAside`), a page of Options (from the right going forward, from the left going back), the toolbar's tabs sliding aside as one is dragged |
| `Theme.motion` | spring, response 0.35, damping 0.85 (Home's) | What moves in place: a tab's or a choice's capsule, a card under the pointer, cards gliding to their places as notes are sorted or filtered, Home's wall, a dragged row's neighbours sliding aside |
| `Theme.settle` | spring, response 0.30, damping 0.86 | What comes back to rest: a card let go after a press, the cards and the List's lines arriving as a view shows (from 14 points lower, fading in), a floating panel arriving (`Theme.arrival`) |
| `Theme.quick` | ease-out, 0.14 s | A hover, a check, a press, a drop target lighting up, the page an Options page replaces fading out |

- **One slide for every note.** Opened full page, from Home, Cards, List, Table or a board, a note slides in on `slide` and leaves by the same path backwards (`NotePageTransition`). Opened beside the view (`NotePanel`), it moves with the cards that make room for it: the view takes its new width at once, and the panel and the cards glide together on a spring as long as `motion`, without its bounce, opening and closing alike. A note no longer grows out of its card.
- A card or a pill that opens something gives under a press: it shrinks to `Theme.pressScale` (0.97) on `Theme.quick` and comes back on `Theme.settle` (`.buttonStyle(.pressable)`).
- A choice's light capsule slides from one option to the next with `matchedGeometryEffect`, on `motion`.
- Home's folders open on their own spring, `FolderMetrics.spring`, one intended exception; the name of an effort, which changes letter by letter in 0.55 s (`EffortSlider`), is the other. Two other things are not motion and keep their own timing: the pulse of a loading placeholder, and the fading highlight on text found in a note (iPhone).
- **Reduce Motion**: nothing slides, glides or arrives; it changes at once, or fades on `quick`. Check `accessibilityReduceMotion` (`CardMotion.reducesMotion` in AppKit) wherever a slide or a spring is started.
- On iPhone, pushing a screen stays the system's navigation slide.

## The app icon

- Ten icons in Settings' gallery plus adaptive Ink, from [BRAND.md](BRAND.md): `App/Shared/AppIcon.icon` (Ink, the app's own, adaptive) and `App/AgateMobile/Icons/AppIcon-<Name>.icon` (the eight accent colors plus `AppIcon-White.icon` and `AppIcon-Black.icon`), built into both apps.
- The icon follows the accent color until one is picked in Settings › Appearance (`AppIconChoice`, with `AppIconOption` covering the eight accent icons, adaptive `.accent(.ink)`, plus fixed `.white` and `.black`). The Mac's gallery shows the ten icons in two rows of five, the chosen one outlined (`choiceOutline`, `Theme.blockRadius`); the iPhone shows them in a small sheet, large and side by side, opened from a line that has the icon itself as its symbol; with Ink following the accent, the gallery highlights White in light mode and Black in dark mode.
- Each `.icon` has three glass layers without translucency (`Pierre.svg`, the stone, 808 px wide on a 1024 px canvas; `Bande.svg`, the band; `Coeur.svg`, the core; each centered) in the accent, its band tone and its core tone, over a flat background of 12% of the accent in white (white and black, the band in the background's color, for the monochrome icons), and grays for tinted mode. When the icons' pictures change, `AppIconChoice.artwork` goes up by one, so an iPhone showing an alternate icon draws the new one.
- Colored icons, White and Black stay the same in light and dark mode; the app's own icon, Ink, adapts natively (black on white in light mode, white on obsidian in dark mode).
- On iPhone, the Home Screen icon changes with `setAlternateIconName`, and iOS tells the user each time. On Mac, the Dock shows the chosen icon while Agate runs; the Finder keeps the app's own, Ink, until Agate is distributed outside the App Store.

## Components

Before writing a control, check whether it exists here. The chat's are in `App/Shared/Chat`. Only create a new one if nothing fits, and put it in `Components.swift`.

| Component | Use | Where |
| --- | --- | --- |
| `.cardBackground(radius)` | Gray surface of a card, tile or group | iPhone |
| `choiceOutline(isChosen)` | Accent outline of the chosen card or tile | Mac, iPhone |
| `.accentTint()` | The accent on one control that takes it: the default button, a checkbox, a slider; a switch takes `.switchTint()`, whose Ink stays readable under a white knob | Mac, iPhone |
| `TileStyle` / `.buttonStyle(.tile(chosen:))` | A panel's tile, darker on hover | Mac |
| `PressableStyle` / `.buttonStyle(.pressable)` | A card or a pill that gives under a press: the Cards view on iPhone. The Mac's Cards view, drawn by AppKit, does the same with Core Animation (`Theme.quickDuration`, `Theme.settleResponse`), and its hover fades on `Theme.quickDuration` | Mac, iPhone |
| `Theme.arrival` | How a floating panel arrives: from 0.97, fading in, from its top, on `Theme.settle` (⌘K, the floating windows) | Mac |
| `MasonryLayout` | Columns of different heights, each child under the shortest: the pictures of ⌘K and of the iPhone's search | Mac, iPhone (`App/Shared`) |
| `CapsulePicker` | A choice between a few options, as text or symbols (`symbol:`, the theme in the Mac's Settings › Appearance) | Mac, iPhone |
| `TabStrip` (`CapsuleTab`, `ChosenCapsule`) | The one bar of tabs, for what changes the notes a page shows, on a glass capsule; a symbol before each name when it tells them apart | iPhone |
| `.textFieldStyle(.gray)` | Gray field with no border | Mac, iPhone |
| `CheckBox`, `.toggleStyle(.box)` | The app's square checkbox | Mac, iPhone |
| `.toggleStyle(.accentSwitch)` | Switch in the accent color, set on the app's root and on each sheet | iPhone |
| `PrimaryCapsuleButtonStyle`, `SecondaryCapsuleButtonStyle` | Full-width action, in the accent or gray | iPhone |
| `AccentSwatch` | A round swatch of an accent choice in Settings, ringed when chosen (diagonally split black/white for Ink), its name under it | Mac |
| `AccentGallery` | The nine accent choices (eight colors plus Ink) in one quiet row, in Make Agate Yours: a small round swatch each, the chosen one ringed, its name once under the row | iPhone |
| `PebbleRow` | Make Agate Yours on iPhone: the ten icons (eight accents plus White and Black) in one row that scrolls sideways, small, shown only when Match Accent Color is off | iPhone |
| `PebbleGallery` | The ten app icons (eight accents plus White and Black) in Settings › Appearance, in two rows of five, the chosen one outlined | Mac |
| `AppIconSheet` | The same ten in a sheet, side by side | iPhone |
| Property eye (`FieldEyeButton`) | Right of a property in a note, a PDF or an image on Mac, on hover (always visible when the property is hidden): a click hides it or shows it again in the base's notes. Drag a property's name up or down to move it, Modified and Created included | Mac |
| Edit under the properties (`FieldsOrderSheet`) | On iPhone, opens the base's list of properties, Modified and Created included: drag them to reorder, and the eye on the right hides them or shows them again in the notes | iPhone |
| `SectionTitle` | Title above a group of rows, in the faint gray | Mac, iPhone |
| `.glassMenuRow`, `.glassMenuTitle`, `.glassMenuPanel` (`GlassRows`) | The rows, group titles and panel of glass of the chat's lists | Mac, iPhone |
| `GlassMenu` | A menu of those rows beside its button, for logos a system menu can't draw: Settings › AI. A delete in it is `isDestructive`, red | Mac |
| `GlassSearch` | The search on top of a list, in a capsule of glass; at the bottom of All Chats on iPhone | Mac, iPhone |
| `MenuPanel`, `PanelRow`, `CheckRow` | A panel under a toolbar's button, laid out as a menu: Options, the views, the vault switcher | Mac |
| `HomeOptionsMenu`, `BaseOptionButtons`, `ViewOptionButtons`, `MenuLine` | The Options as the system's menus, each line with its symbol and, under its name, what it is now | iPhone |
| `OptionsSheet`, `PanelLine` and its kin (`PanelParts`) | The pages of Options too rich for a menu, in a sheet: lines that open a page, act, check, type or move | iPhone |
| `RowButton`, `DiscButton` | What a row can do, a symbol alone; a small round button, as Send, Save, Cancel | Mac, iPhone |
| `ModelLogo` | An app's or a provider's logo, with its disc: app, API key or local | Mac, iPhone |
| `EffortSlider` | How hard a model thinks: the level's name, then a dot for each | Mac, iPhone |
| `Stone` | Agate's stone in the accent's three tones | Mac, iPhone |
| `EmptyState` | A page or view with nothing to show (empty, filtered out, locked, missing): a small thin icon, one gray line, a small button in the accent if there is something to do (`StateButtonStyle`) | Mac, iPhone |
| `LockedPlaceholder` | A locked base, note or file: `EmptyState` with the padlock, "Base 2 is locked." and Unlock | Mac, iPhone |
| `FloatingWindow` | A window floating over the page where ⌘K opens: its title small and gray above, its glass, then `EscKey` ("to cancel", "to close"), or nothing for a window only its own button closes | Mac |
| `.floatingPanel()` | The glass of a floating window that holds more than a name, `panelRadius` corners | Mac |
| `NameCapsule` | A floating window that asks for a name: one glass capsule, the icon of what is named, the name typed in place, `ArrowButton` | Mac |
| `EscKey` | The esc key drawn as a key, then what it does in gray; a click presses it | Mac |
| `ArrowButton` | The round button in the accent with a white arrow that ends a name's capsule, gray while the name is empty | Mac |
| `.nameCapsule(…)` | A name asked over the blurred page: its title small and gray, a glass capsule just above the keyboard with the name and the round arrow, the glass cross beside it | iPhone |
| `CloseButton` | The cross that closes a settings sheet | iPhone |
| `.labelStyle(.row)` | Action row of a sheet: gray icon, black title | iPhone |
| `.pageBackground()` | Form or list on the page color; rows in `listRowBackground(Theme.card)` | iPhone |
| `PageHeader`, `RoundButton` | Large page title and round glass buttons | iPhone |
| `TagChip` | Tag or Select value | Mac, iPhone |
| `KindMark` | After a title: "PDF", an image's extension ("PNG", "JPG"…) or a padlock | Mac, iPhone |
| `StarsView` | Rating in stars | iPhone |
| `BaseIcon` | A base's emoji or symbol, in gray | Mac, iPhone |
| `ItemCard` | A note as a card | iPhone |
| `TableEditor` | A note's table, edited in place: cells to type in, a gray "+" for a column or a row, a cell's menu to insert or delete; it scrolls sideways when wider than the page. Its Markdown never shows | Mac, iPhone |
| `MoveDrop` | Drop target that moves (no green "+") and lights up in `Theme.accentFill` | iPhone |
| `BarKey`, `BarPanel` | Key of the glass bar above the editor's keyboard, and the panel that opens above that bar | iPhone |

## Views

A base's notes show in one of three layouts: **List**, **Cards** and **Table**. The rest is a setting of the view, never a layout of its own, the same on Mac and iPhone:

- **List**: a note after the other across the page (`ChecklistController`, `ChecklistLayout`). On Mac, one line: its title, then its fields packed at the end, side by side with the same spacing (`CardFields.drawList`, as Compact), on up to 60% of the line; what does not fit ends in "…", never dropped unseen. On iPhone, its title on up to two lines, and its fields under it, onto the next line when one is full. Under the pointer, a capsule on `Theme.card`; open, a capsule in `Theme.accentFill`. No image (Cards are for that), no text, no card, no field to add notes (New Note does).

- **Group**: sections in a List, columns in Cards (a board, by a Select field, cards dragged from one to another), groups in a Table. `ViewConfig.layout` (`ViewLayout`) names what shows: `.board` for grouped Cards, `.checklist` for a List with a checkbox. A view's icon is always its layout's. Older `kanban` and `checklist` views are read as such, and one still named Kanban, Board or Checklist takes its layout's name (`BaseConfig.merged`).
- **Checkbox** (List): a round box before each title; checked notes come last, under a "Done" that folds, or not at all with Hide Checked.
- **Fields** (Cards, a board): how a card shows its fields, `FieldStyle`: **Labels** (each type's symbol and name over its value, the cards' default), **Icons** (each value after its type's symbol), **Compact** (the values one after another, wrapping). Drawn once, by `CardFields` on each device. A field the note has no value for does not show; nothing goes past the card's edge.
- **Cover** (Cards, a board): rounded, inside the card's edge (8 points, 7 on the board), never cut at it; its format Landscape, Square, Portrait or Original (the picture whole, at its own proportions). In the Cards grid, a note without a cover keeps its room, empty (a quiet fill, no symbol), so the cards line up; on the board it keeps none.
- **Columns** (Cards): how many columns of cards fill the view's width, a slider from 1 to 10 with a reset to 4, as Home's Columns; the cards stretch to the width, and a narrow window shows fewer columns rather than cards under 150 pt. A card size saved by an earlier build reads as the columns it held in a usual window, until a count is picked. On iPhone, Columns offers 1 to 3 for the phone's own width.
- **Card Size** (a board): how wide the cards are, a slider of notches, offered with or without covers; Cover Format only once the view shows covers.
- **A note locked on its own** (in a base that is not locked) carries a small padlock right after its title wherever it shows: the List's line, a card, the Table's title, Home's page of it; closed (`lock.fill`) while locked, open (`lock.open`) while unlocked for now, in the secondary color (`CellDrawing.kindMark` on Mac, `KindMark` in SwiftUI). A note of a locked base carries none: the base shows the lock.
- **Open Notes**: beside or full page, the same in every layout; how each comes in is in Motion.
- **Reordering in Options**: the views (Options › Views) and the shown fields (Options › Fields) are moved as the sidebar moves a base (`PanelReorder`): the row lifts on a `Theme.chosen` capsule with a short shadow and follows the pointer, the others slide aside on `motion`, and the place it will land shows as a capsule in `Theme.accentFill`. No system drag, no blue line. On iPhone, holding a line starts it (`PanelReorderList`), so a drag still scrolls; a field's options move the same way.

## Screen patterns

- **Welcome** (no vault open): kept simple, one decision at a time, and on the page: no extra window or step for what can sit beside the button. The very first time, on both devices, "Make Agate Yours" comes first, once (`didPersonalize`): the pebble of the icon chosen, then the theme (`CapsulePicker`), the accent color (the round swatches) and the app icon (Match Accent Color; the icons only when it is off, on iPhone in a small row that scrolls sideways), saved as in Settings › Appearance and seen at once, and "Continue" in the accent. It comes before the vault so the rest of the welcome already shows in the colors picked. On iPhone, the pebble of the accent color, "Agate" and one line in the middle; at the bottom, within thumb's reach, "Create a Vault" in the accent and "Open a Vault…" in gray, then a quiet "Import Notes…". Vaults opened before show above the buttons. "Create a Vault" puts the name field where the buttons were, with "Create Vault"; the vault goes next to the vaults made before, and only the first one asks where in Files. On the Mac, the screen sits on the page: the pebble, "Welcome to Agate" and one line, then three doors side by side (`WelcomeDoor`): "Create a Vault", "Open a Vault…" and "Import Notes…", gray tiles in `Theme.card` with a gray symbol, a title and one line, darker under the pointer. Return takes "Create a Vault". The Import door has a dashed `Theme.border` edge: a folder can be dropped anywhere on the window, and while one is held over it the door takes `Theme.accentFill` and the accent outline. "Create a Vault" keeps the doors: it takes the accent outline and the two others fade (a click on one leaves the name behind). Under them comes one capsule in `Theme.card`: the name, typed in place; the place as a quiet button (its symbol, "iCloud Drive › Agate" and a chevron, `VaultLocationLine`, whose popover lists iCloud Drive › Agate and Other Location…); and at its end a round button in the accent with a white arrow (`ArrowButton`, drawn by the app). The name starts empty, with the caret in it and "Vault Name" as its placeholder; the arrow stays gray until a name is typed. Under the capsule: `EscKey`, "to go back". Return creates, Escape goes back to the doors. While no vault is open the window's toolbar shows only Back and Forward (no sidebar button, tabs or Search), and they go through the welcome's steps: the preview or the name back to the doors, the doors back to Make Agate Yours, Forward to the step just left. No back button sits on the page.
- **Home** (`App/Agate/Views/Home/`, `App/AgateMobile/Views/HomeView.swift`, `HomeBases.swift`, `HomeFolderArt.swift` and `HomeParts.swift`, `App/Shared/FavoriteFolder.swift` and `HomeWallParts.swift`): the reference for the rest of the app (see "Where the design is going"). On Mac, Favorites, then the wall titled Recent. On iPhone, which has no sidebar, no line for the vault's name: the first section's title stands beside the page's two round buttons, Options and the open vault's icon, whose menu lists the vaults, each with its icon and the open one dimmed, New Vault…, Open Vault…, Lock Everything and last Settings (`VaultSwitcher`). Recent comes first, its last ten notes in a row, one height for all, each picture at its own shape, whose title opens the wall on its own page (`RecentScreen`), then every base (`HomeBases`), the favorites first with a star, in two columns or three, the collections as tabs that narrow them (`TabStrip`). Each folder is a base (`FavoriteFolderArt`): a back and a front of glass tinted with the accent (in the dark, and in the light too for Ink, a gray back that stands out of the page and a clear dark front the notes' colors come through), the base's last three notes standing in it as small cards, the count large in the front's corner, a lock for a locked base; under the pointer or a finger it opens, the cards rise and spread (`FolderMetrics.spring`). The wall (`WallLayout`) lays the recent notes in columns (five on Mac, fewer as the window narrows; two on iPhone), each in the shortest column; a picture or page square or wider takes two. A picture carries its title, base and date at its foot on a rising blur; a note without a picture is a page of its text on `Theme.card`. Wall cards have no shadow, and under the pointer grow a little. The kinds of notes (All, Pictures, Notes, Files) are tabs on the same glass capsule as a base's views: in the toolbar's views bar on Mac, `TabStrip` on iPhone, where Back and the title leave as the page scrolls down, the tabs going up to their place, and come back as it scrolls up. Options on Home opens Home's settings: on Mac columns, spacing, sort, what cards show (`HomeOptionsPanel`); on iPhone the folders' columns, sort, Show Recent and what cards show, in a menu (`HomeOptionsMenu`).
- **Options on iPhone**: the system's menus, with the Mac's names and symbols. **Home's**: Columns, Sort By and Show Recent, then Cards Show and its four switches, checked, the menu staying open as they change. **A base's**: Views, each with its own options, New View and Reorder Views…; Fields… and Note Templates…; then the same lines as holding the base on Home. **A view's**, from Views or its tab held: Rename View…, Icon…, Layout with what the layout has, Visible Fields, Filter…, Sort…, Group, Duplicate View and Delete View…. A line whose name ends with "…" opens a sheet, half the screen then all of it, whose pages push as in Settings (`OptionsSheet`): filters, sorts, fields, templates, an order to change. Names are asked in the name capsule, deletions in an alert.
- **Import**: one way in, "Import Notes…", for a folder of notes or an Obsidian vault: the app tells which it is. On the Mac welcome screen it is the third door; over a vault, the Import Notes window floats with two doors of the same kind, side by side and sized to them: "Import Notes…" with its dashed edge, and "Folders of This Vault". On iPhone, Settings › Import has the same two rows. The new vault's place is a `VaultLocationLine` under the preview, never a pop-up menu. The preview is quiet: the title is the new vault's name, edited in place; the bases are one-line rows in a gray card (checkbox, icon, name, fields in gray, count), those of a collection under its name. When the folders go deeper than one level, one sentence says which folders become bases: "Make a base of each second-level folder, with the folders above as an Area property." The words that change are tokens in the accent with a small chevron, always on a quiet `Theme.fill` capsule; under the pointer the capsule darkens (`Theme.hover`) and the chevron dips: on Mac each opens a popover with a `CapsulePicker` and one line on what it does; on iPhone each is a menu, and the sentence wraps (`SentenceLayout`). Deeper folders go in a Folder property; the folders above are collections, or an Area property that merges the bases of the same name. Beside the bases (on iPhone, behind a Bases / Folders `CapsulePicker`), the folders show as a tree: a folder that becomes a base takes the base's icon, the others say in gray Folder, Area or Collection. On Mac, a base under the pointer lights its folders in `Theme.accentFill`. Folders of code projects' dependencies (`node_modules`, a Python environment) are never read. Reading and copying take a fraction of a second: no waiting step. Once done, the app is in the vault, and a toast says what was imported ("Garden imported: 7 bases, 38 notes."), with Details when files stayed behind. No note is made for the user.
- **Settings**: the same sections in the same order on both devices: the vaults first, then Appearance, Security, AI, Import; on iPhone Save to Agate comes after Appearance; on Mac the first pane is General, and Shortcuts and Web Extension come last. On Mac, **AI** is one page of what the chat can answer with, each with its logo and a switch: Apps, API Keys, Local Models, each ending with its own Add, a gray + and its name in the text's color, as New Vault…: only the switches take the accent. The model itself is picked in the chat. **Agate looks for apps only once allowed**: at first a row shows the logos of the ones it knows (Claude Code, Codex, Gemini CLI, GitHub Copilot, OpenCode) with Find…, which asks before it looks; the apps found take its place, Refresh looks again, and Stop Finding… under the list, after the time of the last look, asks and forgets what was found. No switch: looking is something done once. **One is added and changed on its row**, as a shortcut is written where it will be: no page, no sheet. Add App…, Add Key… and Add Server… are menus of logos, as “…” is of symbols, on the same panel of glass as the chat's models (`GlassMenu`), beside their button; the one picked takes its row, with one field, Cancel and Save in circles, and under the list what went wrong or where to get a key. An app Terminal finds is added without a word; only one it doesn't find asks where it is. “…” on a row, or a right-click, changes its key, its address or its place, and removes it, asking first when a key goes with it. Off, everything under Use AI stays in its place, dimmed. Appearance holds the theme, the accent color, Boring Mode and the app icon. On iPhone (`AppearanceSections`), each is one row as on the other pages, its value on the right: the theme, the accent color (each after its dot) and the bar's button open the system's menu, and the app icon its sheet (`AppIconSheet`). **Boring Mode**, a switch under the accent color, is on by default: the page stays white or black. Turned off, the accent tints the page (`Theme.page`, `PageTint`: 10% for the eight colors, or 4% soft paper / 8% matte charcoal for Ink) and the toolbar's veil over it; what is white over it in light mode (`Theme.chosen`, `Theme.raised`) stays pure white (`PageTint.chosenAmount = 0`) so chosen controls keep clear contrast. Cards, fields and fills are translucent grays that take the tint on their own; glass and the accent stay as they are. A new white surface over the page takes `Theme.chosen` or `PageTint.chosenWhite`, never `.white`. **The vaults** are a list: every vault on one row after its icon, the open one's in the accent, with its notes and iCloud state, each with a chevron that opens its own page; New Vault… and Open Vault… end the list. On Mac the list is the top of Settings › General, followed by At Launch (Reopen Last Session's Tabs), Markdown Files and the language, which are the app's; the vault's page opens in the pane, with a "Vaults" button back. On iPhone the list is the top of Settings' first page, above Appearance, Save to Agate, Security, AI and Import: there is no separate Vault page. A vault's page has its name (typed in place), its icon once open, its folder (Location and Show in Finder on Mac), its contents and iCloud state once open, or Open Vault, then "Forget This Vault…" (destructive, asked to confirm; Close Vault above it on iPhone). Forgetting the open vault closes it and Settings, back to the welcome screen, and Agate no longer lists it or reopens it, even when it is the only one; its files stay where they are. On iPhone, it is laid out as a list's page in Apple's Reminders: the icon in a circle over the name, in one card, then a row each for the rest, after its symbol. On iPhone the welcome's list of vaults has "Forget Vault" in each row's context menu. **Descriptions are rare**: a setting gets a gray second line only when its effect isn't obvious or can't be seen (a privacy risk, files that stay, where notes come from), in a few words. Never explain what the user finds by trying it, as Boring Mode. For a vault, the word is always "Forget", never "Remove" or "Delete", since nothing is deleted; an API key is really deleted from the device, so Settings › AI says Remove, in red.
- **The vault switcher** (Mac) is in the toolbar, by the sidebar's button, as Safari's Tab Groups: the vault's name and a chevron on a native toolbar button (`VaultToolbarButton`), no glass of Agate's own, on a capsule of its own apart from the sidebar's button. It opens, below it, a panel laid out as a menu but drawn as Options (`VaultPanel`, `CheckRow` and `PanelRow`), so it takes Agate's accent: the vaults, the open one checked, with ⌃1 to ⌃9; then New Vault… and Open Vault…; then, once encryption is on, Lock Everything or Unlock Everything. No gear: Settings is in the app menu (⌘,). A menu Agate opens from its own button is such a panel, never a macOS menu; only the menu bar's menus and right clicks are macOS's. No + in the bar: a base or a collection is made from a right click in the sidebar, the File menu, ⇧⌘N or ⌘K. On iPhone it is the round button of the open vault's icon on Home, whose menu is the system's, with the same entries, then Settings. **A vault has an icon** (`VaultConfig.icon`, kept in the vault, so every device shows it), an emoji or a symbol as a base's but without a color, a box (`archivebox`) until one is picked in the vault's page of Settings; Open Vault… is a folder, never the box.
- **The Mac sidebar**: Home, Favorites, then the bases by category. The chosen row is a flat gray rounded rectangle (`Theme.hover`, `Theme.rowShape`), no glass; a row under the pointer, across its whole width, the same gray, fainter (the same gray as under the pointer everywhere: the views' rows and cells, panels, buttons). Under the pointer, a base's icon gives way to an arrow on a small gray circle, set in from the row's highlight as much on the left as above and below (`UnfoldArrow`); a click on it turns the arrow down and unfolds the base's views under it, set in past the icon, each its icon and name. A click on a view opens the base on it; a click on the base's name still opens the base. Unfolded, the open view's row is the chosen one, not the base's. A view's row is dragged among its base's views to put them in another order. Each row remembers whether it is unfolded, a favorite apart from its twin in its category. A base whose notes are locked has no arrow. Notes dropped on a view's row go into its base.
- **The chat** (Mac, ⌘J): a card of Liquid Glass on the right, inset 10 from the window's edges, without a shadow of its own. Its controls: Hide in a circle on the left; no title. New Chat, All Chats and Open as Page are their symbols alone on the right, without a capsule. **All Chats** lists every chat of the vault in the conversation's place, newest first under the day it was had, one line each with its hour, a trash in its place under the pointer, Undo after it; the search is on top, in the card as in the page, and reads what was said too (on iPhone, it is at the bottom). Hide becomes the way back. The chat shown keeps a gray fill, the row under the pointer takes a lighter one, and a gap keeps them apart. The sidebar has the last five chats, then All Chats, which opens this list. As a page, the same list, with the same search, is a menu of glass under its button. At the bottom, the model in a circle, a **robot** (`robot` in the catalog, drawn as a symbol: no SF Symbol is one), which lists the models on one panel of glass over it: a search, a filter by where they come from (All, then a star, and the terminal, the key and the chip of the discs, in thinner lines), the starred ones, then the others under the name of what offers them, each as its app or provider names it. Each has its logo, with a small disc in its corner for an app (Lilac, a terminal), an API key (Honey, a key) or a local server (Ash, a chip), in the color's band tone with its symbol in the core tone, the same in light and dark: the one place with several colors at once, as the logos. The star shows under the pointer, the one in use is checked in the accent. At the foot, how hard the one in use thinks, when it says it has several levels: the level's name, then a slider with a dot for each (`EffortSlider`). As the knob passes a dot, the name gives way to the next letter by letter, through a blur, up when the effort rises and down when it falls. It reads Auto, dimmed, until a level is picked, when the model doesn't say its own; a click on the name goes back to that. A click on a model leaves the panel open, for its effort; Return picks it and closes. Then the field, which holds text and Send once there is something to ask. **With no model yet**, four logos held as cards in the middle, Bring Your Own AI and one line under them; the robot is dimmed and the field is a button in its shape, Connect a Model…, which opens Settings › AI. What is open is already named in the field, `@Reads` in the accent: Backspace takes the whole name out, and the name follows what the window shows until a question is begun. `@` lists names on one panel of glass over the field, an icon and a name for each, what is open first, no titles and no counts. Before the first question, the person's first four **shortcuts** as pills over the field; as a page, the pills in a row over the field, which is where it stays once the chat begins, and Agate's stone in the middle (`Stone`), alone, in the accent's three tones. A shortcut is a question kept (`ChatShortcut`), “@This” in it naming what is open: with nothing open, those about This are not shown. The few Agate starts with are changed and deleted like the others. A pill's menu has Edit…, Delete and Manage Shortcuts, which arranges them in place, as Control Center's Edit Controls: each takes a minus to delete it and stays still, a click opens it and a drag moves it, then New and Done. A question's menu has Keep as Shortcut…. `/` at the start of a question lists them on the same panel as `@`, New Shortcut… at the end, the way to make one; the row under the pointer has its pencil and its trash, and is dragged to another place. A shortcut is written **where it will be**, wherever it was opened from: its pill over the field, edged in the accent, its question in the field, Cancel in the model's place and Save in Send's; the conversation steps back meanwhile. Changes to review are rows between hairlines, their values drawn as the table draws them, then Discard and Apply, half the width each. Every list of the chat and of Settings › AI is drawn by `GlassRows.swift`: the same rows, titles, search, corner radii and grays, and the same symbol for the same action. What is read is `Theme.chat`, what is said beside it `Theme.chatSmall`; every small round button is a `DiscButton`. Under an answer that changed notes, one small line says which, with Undo in the accent, until the next question: it puts the notes back as they were, but for one changed again since. **Open as Page** is one move: a sheet of the page's color grows out of the card to the window's edges, over the glass, and the conversation and the field slide with it to the middle, their width following. What shows in both is one view all the way: the conversation wraps its lines as it widens, each shortcut glides from the pile to the row, and only the stone comes and goes.
- **The chat** (iPhone): a panel of glass that grows from the bar, over the page it is about, already named in the field (`@Reads`); not there with AI off. A new chat opens as a page, its field ready and the keyboard up, as search does. One under way opens on half the screen, to be read, and becomes a page once it is pulled up, its field is touched, a question is asked, or the models or All Chats are opened. Pulled down, or closed with the cross on the left or a tap beside it, it goes back in the bar. All Chats and New Chat are `RoundButton`s on the right. The messages, the field, the robot's models, `@`, `/`, the shortcuts and the effort are the same views as on the Mac (`App/Shared/Chat`), with rows of 44 and text that follows the size picked in iOS. What a pointer shows, a long press has: Edit… and Delete on a shortcut, Save as Note and Delete Chat on a chat, which a swipe deletes too. Before the first question, the stone in the middle and the shortcuts over the field, which the keyboard lifts. Return starts a line; Send is the arrow. **All Chats** takes the conversation's place in the panel, its search at the bottom, near the thumb. A note opened from an answer opens on the page behind, and the panel goes back in the bar: the chat, opened again, goes on, about that note. No app answers on iPhone: neither the terminal's filter nor Apps in Settings › AI, which is otherwise the Mac's, before Import.
- **The Mac toolbar**: the sidebar's button, the vault switcher, then the window's tabs, Back and Forward at the start of their glass bar, as Safari's (`TabsToolbarView`; with no vault open, Back and Forward stand alone for the welcome); on the right, the open base's views with Options at the end of their bar, then New Note on its own, then the chat, with AI on, and Search on one capsule: `[views | Options]  [New Note]  [Chat | Search]`. Options sets the open view, so it shares the views' glass bar; New Note, the main action, stands apart, as the button to write in Notes or Mail. The views (`ViewsToolbarView`), as the tabs: each is its icon, the open one on the lighter capsule with its name, so one click changes the view; a right click on a view renames, moves or deletes it, and Options › Views lists them all, with no check: a click opens a view's options, and New View adds one. Short of room, the tabs narrow first, then the views leave the bar from its end, the open one always staying (Options › Views still lists them). On iPhone the views stay named tabs under the bar.
- **iPhone pages**: large title with `PageHeader`, content at `Theme.margin` from the edge, `Theme.page` background.
- **Settings sheets** (Settings, icon, import report): a `CloseButton` cross at the top left, where Back stands on the pages after the first, as the chat's; no Done button. One leaves from the same side everywhere; only the search row and a name's capsule keep their cross beside the field.
- **Floating windows**: what opens over a vault to name, import or set up something floats over the page, never in a system sheet. On Mac it floats where ⌘K opens, under the toolbar, over the page blurred and veiled; on iPhone, a name's capsule floats just above the keyboard, as the search row. Its title is small and gray above the glass (`Theme.sectionTitle`), never in it: no icon in a circle, no large title, no line above the buttons, no Cancel. Under the glass, `EscKey` closes it ("to cancel", or "to close" when nothing is lost); a click beside it does too. On iPhone, the glass cross beside the capsule closes it.
  - **A name** (New Base, New Collection, Rename Base, Rename Collection, Rename Note, Rename Vault; on iPhone also Name Your Vault): one glass capsule (`NameCapsule`, `.nameCapsule`), the icon of what is named if it has one, the name typed in place (selected when it is changed, empty with a placeholder such as "Base Name" when it is made), and `ArrowButton`, gray until a name is typed. Return takes it. Never an alert with a field.
  - **More than a name** (Import Notes and its preview, Import Details, Turn On Encryption, Your Recovery Key, Enter Your Recovery Key): `.floatingPanel()`, its content directly on the glass, its buttons capsules at the bottom (`.buttonBorderShape(.capsule)`), the action in the accent on the right, Back in gray on the left. The recovery words have no `EscKey`: only "I Wrote Them Down" closes them.
  - Confirmations (Move to Trash, Delete View, Forget Vault, errors) stay the system's: `confirmationDialog` and `NSAlert` on Mac, `alert` on iPhone. The iPhone's large sheets (Settings, an icon, an import's preview and report) stay sheets with `CloseButton`.
- **iPhone forms**: `.pageBackground()`, each `Section` in `.listRowBackground(Theme.card)`, rows in `.labelStyle(.row)`.
- **Destructive actions**: in red with the trash symbol, as every row of a panel or sheet has its symbol: `PanelRow(title: "Delete View", isDestructive: true)` on Mac, which adds the trash, and `PanelActionLine(symbol: "trash", title: …, isDestructive: true)` on iPhone, or a menu's destructive button. In a page of Settings, they are red words alone, as in iOS's own: Close Vault, Forget This Vault…, Delete Crash Reports. The buttons of a confirmation and swipe actions stay text only. They ask for confirmation when they can't be undone: `confirmationDialog` on Mac, `alert` with a `Cancel` button (`role: .cancel`) on iPhone, where iOS 26 hides the Cancel button of a `confirmationDialog` opened as a popover.
- **A note's swipe and context menu**: `ItemActionButtons`, Move to Trash first in the swipe, so a full one moves to the Trash, and last in a menu, after a divider. A base's menu ends with it too. It is the same word everywhere: a base or a note is moved to the Trash, never deleted.
- **A favorite** is a star everywhere, `star.fill` beside a name; the sparkles are the AI's.
- **States**: see "Quiet states" below.
- **Tables**: a table is edited in its grid (`TableEditor`), never as Markdown. Grid with `Theme.cardRadius` corners, bold header on a quiet fill, gray lines, cells never cut: the table scrolls sideways.
- **The caret and selected text** are in the accent in every text view and field on Mac (`Carets`, in `App/Agate/Appearance.swift`; the selection at `Carets.selectionOpacity`), and through the windows' tint on iPhone; macOS would draw them in its own accent. Menus' highlight and a field's focus ring stay the system's, in the Mac's own accent.
- **Notes**: only links and checked boxes are in the accent. A link is the same in every color, Ink included: the accent with a thin underline in the accent at 40% (`MarkdownStyler.linkAttributes`), as is a web address in a list or on a card, by its site's name; in Ink the underline is what sets a link apart from the text. Tags, footnotes, quote and callout bars stay gray; a callout's title is bold, in the text color. On iPhone, the editor takes the system's text styles (`.body`, `.title1`…).
- **The iPhone's bar** (`Dock`): Home, the tabs, Chat and Search on one capsule of glass, their symbols alone, 56 pt high, less than the system's tab bar, which holds names, and 26 from the screen's edges; beside it, the + alone on a disc in the accent. The same everywhere. The house is lit, filled on `ChosenCapsule`, on Home alone: anywhere else it is the way back. All are Apple's, the tabs' being Safari's (`square.on.square`), filled while they show. The + makes a note in the base open, or in that of the note open: at once, or from a menu of the base's templates with New Note, blank, last. Elsewhere its menu makes a collection, a base or a note, the note last, nearest the finger, named with where it goes: "New Note in Reads", the base of the note changed last (`newNoteBase`, the same on the Mac). **No note is made without a base.** It opens at once, the keyboard on its title, and **Base** is the first of its properties (`BaseRow`), as of every note's: a tap moves it to another, whose fields take the place of the others. A small gray chevron at the end of its row folds the other properties, on every note at once: folded, only the base stays under the title. A file put at the top of the vault outside Agate is left there, marked No Base in Recent and in search until a base is chosen. It is ours, since its glass is what opens: it grows into the chat's panel, and narrows to the search field; the + leaves first. The pages fade under it, and the keyboard covers it. What is on the glass fades out, then what comes in fades in, already at its place: the glass uncovers it from the bottom. The page behind never moves. **As a page scrolls down, the bar folds** to one round button on the left, Home unless another is picked in Settings › Appearance (Bar Button), and the + keeps its place, both 48 pt high; it opens as the page scrolls up, comes to its top, or gives way to another (`DockFold`). What moves the page as the bar folds, such as Recent's title leaving, is never read as a finger's scroll. The buttons gather into the one kept as the glass closes over them, and come out of it one after the other: they are moved, never laid out anew. A tap on the button does what it does on the whole bar, at once; on Home, the house goes back to its top. With VoiceOver, the bar stays whole. The sparkles rise to the stone, the magnifier goes to the head of the field. **With AI off**, the sparkles go and the others share the room.
- **The iPhone's tabs** (`TabsPage`, `PageTabs`): each keeps its own pages over Home, and all come back at the next launch. They show two to a row, as Safari's, each card the picture of its page as it was left, 22 pt corners, ✕ at its top right, its base's icon and its name under it; the one in front is outlined in the accent. The page shrinks into its card as they show, and the one picked grows out of its own; with Reduce Motion they fade. The bar stays, the tabs lit. A page opens in the tab in front, from the search too; holding a note or a base offers Open in New Tab, and New Tab opens Home.
- **A note's banner** (`NoteBanner`, on both devices): the base's first Image field (or link or text a view takes its covers from, `pictureFields`), or the one picked, shows across the top of its notes rather than among their properties, by default. As in Apple's Journal: as wide as the text, 14 pt corners, sharp to its edges, the title under it; 208 points tall on iPhone, 36% of its width on the Mac (160 to 270). A picture taller than wide shows whole, at the left, with nothing behind it: no blur, no gray; or, for a base set to Fill Width (`bannerFills`), zoomed to the same frame as the others, from its top. No image, no banner: the field waits with the empty ones. Its menu: Change Image, View Full Size (Quick Look), for a tall picture Whole Image or Fill Width (for the whole base), for one its frame cuts Position (Top, Middle, Bottom, for that note), Show as Property (for the whole base), Remove Image; back from the Image property itself, its menu on iPhone, its popover on the Mac, or from Edit Properties on iPhone. On the Mac the title follows the banner up, then stays at the top.
- **A web address where it is edited**, a table cell or a note's field, on both devices: the site's name as plain text, and a gray `arrow.up.right` at the end that opens it. The name opens `LinkEditor`: the whole address, on up to six lines, then Open (the accent), Copy, Clear. A popover on the Mac, a sheet of its own height above the keyboard on iPhone; saved as it closes.
- **The icon picker** (iPhone, `IconPicker`): one for a base, a view and a vault. Symbols and Emoji on top in `TabStrip`, the icons six to a row under the names of their categories, the one in use on gray, and the search in a capsule of glass at the bottom, near the thumb.
- **iPhone search**: a page of its own, one plain list without cards nor glass. On opening, the notes changed last; once something is typed, the bases whose name matches, then the notes, best first, the words typed in bold, each with its base and its text on one line, and its picture on the right when it has one: a note without one has no square in its place. The bar's glass narrows to the field, its ✕, a glass `RoundButton`, beside it, and the row follows the keyboard. **All the filters are in one menu**, at the end of the field: All, Pictures, Notes or Bases, then In a Base and With a Tag. The button takes the accent while something is filtered. As a word is typed, the bases and the tags it could name show over the field (`SearchSuggestions`: "In Reads", "#reading"); a tap, or the menu, puts the base or the tag in the field as a token in the accent, and a tap on it takes it out. `#tag` and `in:Base` can still be typed. Nothing links search and the chat.
- **Icons**: SF Symbols, in gray. A base, a view and a vault each have an emoji or a symbol, always gray: only an emoji brings its own colors.

## Quiet states

A page with nothing to show says so as little as it can: no title, no second sentence, no large icon. **One intended exception**: the chat with no model yet, Bring Your Own AI (`ConnectModel`), which has to say whose AI it can be. An empty list of the chat is one gray line, with no icon and no period (No Chats Yet, No Results). Every other such page, on Mac and iPhone, is one of these:

| Case | Shows | Example |
| --- | --- | --- |
| Empty | `EmptyState`: the icon of what is missing, one line, the button that creates it | `doc`, "No notes yet.", New Note |
| Nothing matches | `EmptyState`: the icon of what hid it, one line, a button only if it undoes something | `line.3.horizontal.decrease`, "No notes match these filters.", Clear Filters |
| Locked | `LockedPlaceholder`, or `EmptyState` with `lock` for the app | `lock`, "Base 2 is locked.", Unlock |
| Missing | `EmptyState`: the icon, one line, no button | `doc.text.magnifyingglass`, "This note was moved or deleted." |

- **The icon** is an SF Symbol in its outline form (`lock`, never `lock.fill`), `Theme.stateIcon`, in `Theme.secondaryText`, never in a circle or in color.
- **The line** is a sentence ending with a period, in `Theme.body` and `Theme.secondaryText`, as short as it can be.
- **The button** is a capsule in the accent (`StateButtonStyle`): the system's default button at its large size on Mac, a pill in `Theme.bodyMedium` about 36 points tall on iPhone that still answers a touch `Theme.buttonSize` tall.
- Never `ContentUnavailableView` or a hand-made empty page in a view: always these components.

## Text size (iPhone)

Text follows the size chosen in Settings › Display & Brightness › Text Size, up to the accessibility sizes.

- **Always a text style.** These keep a fixed size, and only these: the round glass buttons (settings, back, +, options, the search's cross), the iPhone's bar, the bar above the keyboard, the icon picker's grid, and large illustrations (the lock screen's padlock, the welcome screen's pebble). That is what iOS does with its bar buttons.
- **No fixed height on what holds text.** Use `.frame(minHeight:)` rather than `.frame(height:)` so rows and pills grow instead of cutting.
- **Measurements tied to text grow with it**: `@ScaledMetric(relativeTo:)`, like the Table's rows and columns.
- **At accessibility sizes** (`dynamicTypeSize.isAccessibilitySize`), the layout changes instead of truncating:
  - the date or time moves under the title;
  - a name takes up to two lines with `.nameLines()`;
  - grids go to fewer columns (Cards to one, Home's folders to two);
  - a property puts its name above its value.

  To switch from one layout to the other, use `AnyLayout(HStackLayout…)` / `AnyLayout(VStackLayout…)`.
- **Fixed-width controls stop growing**:
  - view tabs: `.dynamicTypeSize(...Theme.controlTypeLimit)`;
  - the Table: `.dynamicTypeSize(...Theme.cardTypeLimit)`.

  Set the limit where the view is created, not in its `body`, so its `@ScaledMetric`s see it too.
- On Mac too, text takes the system's styles. A fixed size is only allowed for an icon or an illustration that must keep its exact size.

## Light, dark and accessibility

- Every screen must be right in light **and** dark mode. In dark mode, the page is black and cards dark gray.
- Only semantic colors or Theme tokens, never `.white` or `.black` for a background, except in the Theme itself.
- A button with only an icon gets an `.accessibilityLabel`. A chosen element gets `.accessibilityAddTraits(.isSelected)`.
- Tap targets are at least 44 points on iPhone.

## Interface text

- The interface is **in English**, with the same words on Mac and on iPhone.
- **Title Case** for titles, buttons, menus, tabs and settings labels: "New Note", "Move to Trash", "Remove from List", "No Matching Notes", "Match Accent Color".
- **Sentences** ending with a period for messages and explanations: "Notes you add to Reads show up here, in every view."
- **An ellipsis** when the action opens one more step: "Open a Vault…", "New Option…".
- No exclamation marks, no technical jargon: say what happens and what can be done.

## Writing code

- Take the Theme's tokens and the existing components. A hard-coded value in a view is a defect to fix.
- A rule applies to both apps: if you change a component on Mac, look at its counterpart on iPhone, and the reverse.
- Every type and every token has a `///` comment saying what it is and where it is used, in plain sentences, like the rest of the code.
- Swift 6 with strict concurrency, SwiftUI, targeting macOS 26 and iOS 26.

## Check before finishing

1. Build: `xcodegen generate`, then the Agate (Mac) or AgateMobile (iPhone) target.
2. Look at the screen you touched in light and dark mode. On iPhone, also look at the largest text size, with `xcrun simctl ui <device> content_size accessibility-extra-extra-extra-large`.
3. For reproducible screenshots:
   - create the demo base with `python3 scripts/make_demo_vault.py <folder>/Personal`;
   - on iPhone, launch the debug app with `AGATE_SNAPSHOT=<screen>` and `AGATE_DEMO_VAULT=<folder>/Personal`. The list of screens is in `App/AgateMobile/SnapshotMode.swift`.
   - on Mac, launch a debug build with `AGATE_SNAPSHOT_DIR` and `AGATE_DEMO_VAULT` (the release build doesn't have this mode).
4. Go over the list:
   - no hard-coded color, font or radius;
   - no glass on content, no accent on glass;
   - every empty, locked or missing page is a quiet state, with no title or large icon;
   - no decorative accent;
   - one way to show a choice;
   - the same words and sections on Mac and iPhone;
   - nothing cut at the largest text size.
