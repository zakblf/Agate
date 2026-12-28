# Agate brand guide

Agate is a notes app for Mac and iPhone. The brand comes down to a cut stone, the écrin, in black and white; eight colors dress the rest.

This guide covers the brand: the icon, the colors, the type and how Agate shows up outside the app. The rules for the interface itself are in [DESIGN.md](DESIGN.md), which follows this guide.

## The story

An agate forms very slowly, one layer after another around a core. Cut open, it shows its rings, each one a moment of its growth. A notes app does the same thing: thoughts that build up in layers around what matters.

Everything else follows from that: a stone cut by hand rather than a technical symbol, its layers in the tones of a single color rather than many, and only one strong color at a time.

## The icon

The icon is the écrin: a cut stone seen from above, in three layers nested around a center, like the rings of an agate. The stone is an irregular cut shape, the band a smaller cut inside it, and the core a five-sided facet that reads as a star. Each layer is centered on the icon and traced cleanly, straight facets joined by small rounded corners (36 anchor points in all), so the stone looks cut by hand without looking careless.

![The icon in color, tinted, black on white and white on black, and at small sizes](brand/icon-versions.png)

- **Three tones of one color on a light background.** The stone takes the accent, the band its light tone and the core its deep tone, on a flat background of 12% of the accent in white. The same three shapes give the one-bit versions: black stone, white band, black core on white, and the reverse on black.
- **The stone fills about 80% of the icon's width** (808 px on a 1024 × 1024 canvas, centered), so the core stays clear down to 16 px.
- **One icon in light and dark mode.** Each icon keeps its colors in both modes. On iOS and macOS the stone, the band and the core are three layers of the system's Liquid Glass, without translucency, over the flat background.
- **The versions:** color (three tones on the light background); tinted in grays for iOS's tinted mode; black on white (`White`) and white on black (`Black`) for print, stamps, one-color uses, and as selectable monochrome icons in Settings.

- **Ten selectable app icons (plus adaptive Ink):** one for each of the 8 accent colors, plus **White** (black stone on white) and **Black** (white stone on obsidian). The icon follows the accent color until one is picked in Settings › Appearance. **Ink** is the default accent: its icon, the app's own, adapts between White in light mode and Black in dark mode.

**What we don't do:** add an outline, a drop shadow or effects of our own beyond the system's glass; stretch, rotate or flip the stone; mix the tones of two colors; change the order of the tones (the stone is always the accent, the core always the deepest); set the stone without its background on a busy photo.

The files: `App/Shared/AppIcon.icon` (Ink, adaptive) and `App/AgateMobile/Icons/` (the eight accent colors plus `AppIcon-White.icon` and `AppIcon-Black.icon`) for the apps, each with three glass layers (`Pierre.svg`, `Bande.svg`, `Coeur.svg`) colored in its `icon.json`, and the flat SVGs in [`brand/`](brand/): `icon-light.svg` (Apricot), `icon-tinted.svg`, `icon-mono.svg` (black on white), `icon-mono-dark.svg` (white on black), the mark alone in `logo.svg` (Apricot's three tones, on any background), `logo-black.svg` and `logo-white.svg` (one color, the band cut out), and one icon per selectable option in [`brand/icons/`](brand/icons/), `icon-rounded.svg` (Apricot with the system's rounded corners, for the web and the browser extension) and `social-preview.png` (the repository's preview, 1280 × 640).

## The colors

Ink, black in light mode and white in dark mode, is Agate's default accent. Eight colors can take its place, a vivid palette led by Apricot: each color is close to the most saturated its hue allows, at a similar lightness to the eye. Each has a soft name.

| Color | Accent | RGB | Contrast on white | Contrast on black |
|---|---|---|---|---|
| Apricot | `#FF5A1F` | 255, 90, 31 | 3.1 | 6.7 |
| Coral | `#EE412F` | 238, 65, 47 | 3.9 | 5.4 |
| Rose | `#E93D9A` | 233, 61, 154 | 3.8 | 5.6 |
| Lilac | `#8B4CF6` | 139, 76, 246 | 4.7 | 4.5 |
| Sky | `#2F7BFF` | 47, 123, 255 | 3.9 | 5.4 |
| Mint | `#18A957` | 24, 169, 87 | 3.1 | 6.9 |
| Honey | `#E0A100` | 224, 161, 0 | 2.3 | 9.3 |
| Ash | `#A88779` | 168, 135, 121 | 3.3 | 6.4 |
| Ink (default) | `#000000` (light) / `#FFFFFF` (dark) | 0 / 255 | 21.0 | 21.0 |

One value per color serves both light and dark mode for the eight colors; **Ink** is the monochrome exception, adapting to black in light mode and white in dark mode (with inverted ink on accent-filled surfaces). Links are underlined in every color, Ink included, with a thin line in the accent at 40%: in Ink the line is what tells a link from the text. The eight colors reach 3:1 on white and 4.5:1 on black: enough for a button, a switch or an outline (3:1 required). None is meant for small text on white (4.5:1 recommended): text keeps the label colors, or the core tone below.

**Honey is the exception, by choice:** a gold, `#E0A100`, lighter than the others so it reads as yellow rather than mustard. It reaches 9.3:1 on black but only 2.3:1 on white, under the 3:1 for controls: in light mode its buttons and switches are a little softer than the other colors'. **Ash** is a rosy gray, for those who want almost no color.

**Each color's tones.** Each color has three tones beside its accent, and no others: the background (12% of the accent in white, behind the app icon and for brand backgrounds), the band (a soft tone, the icon's middle layer, also used for tinted glass such as Home's favorite folders) and the core (the color, deeper: the icon's center and colored text on white, where it reads at 5.9:1 to 9.4:1, Honey's at 4.2:1).

| Color | Background | Band | Core | Core on white |
|---|---|---|---|---|
| Apricot | `#FFEBE4` | `#FFC0AD` | `#B73701` | 5.9 |
| Coral | `#FDE8E6` | `#FDB2A5` | `#A91508` | 7.5 |
| Rose | `#FCE8F3` | `#FEB0D2` | `#A61169` | 7.2 |
| Lilac | `#F1EAFE` | `#BEA9FD` | `#5E0CB9` | 9.4 |
| Sky | `#E6EFFF` | `#9FC2FF` | `#014BBC` | 7.7 |
| Mint | `#E3F5EB` | `#A0DEAF` | `#037337` | 6.0 |
| Honey | `#FBF4E0` | `#EECC91` | `#A27408` | 4.2 |
| Ash | `#F5F1EF` | `#DDC9C1` | `#76594D` | 6.4 |

![Each color: its accent, then the background, the band and the core](brand/colors.png)

All the values are in [`brand/colors.json`](brand/colors.json).

## In the app

In the app, the accent is only for acting or choosing, and only one color shows at a time: the one picked in Settings.

- **In the accent:** the default button, links, switches, checked boxes, the outline of a chosen card, and the light (15%) fill of an open row or a drop target.
- **Not in the accent:** backgrounds (white in light mode, black in dark mode, unless Boring Mode is turned off in Settings, where the accent tints the page: 10% of it in white or black for the eight colors, or 4% soft paper `#F5F5F5` / 8% matte charcoal `#141414` for Ink), gray cards, text, gray icons, stars, and glass buttons and bars. These are the system's, so all accent choices sit well on them.
- **A row that performs an action** has its title and its icon in the text's color, not the accent.
- **Tag colors** stay separate: they are labels, not actions. They take the same eight colors, plus Lagoon (`#29A9AF`), a ninth for labels only, never the system's bright colors.

The detailed rules for the code are in [DESIGN.md](DESIGN.md).

## Type

In the app, the typeface is the system's: SF Pro on Mac and iPhone, with Apple's text styles, so the app follows the accessibility settings. Numbers in tables use tabular figures.

Outside the app, two typefaces:

- **Agate Afacad** for the logo and titles: [Afacad](https://fonts.google.com/specimen/Afacad) with the logo's t, so a title never shows a different t from the logo. A geometric sans, calm and round, variable from Regular (400) to Bold (700), upright and italic; the logo uses SemiBold (600). The files are in `docs/brand/fonts/`, under the SIL Open Font License like the original (`OFL.txt`): free, and they can be embedded and self-hosted. `scripts/agate-afacad.py` rebuilds them from Google's files: in every weight it takes the j's hook, turns it left to right and sets it as the t's foot, and it removes the optional t_t ligature.
- **Inter** for running text on the website, close to SF Pro.

## The logo

The stone followed by the name, in lowercase: **agate**, in Agate Afacad SemiBold, outlined to vectors so no font is needed to show it. Black on white, or white on black; never in a color, never with a gradient or a shadow.

- **Files** in [`brand/`](brand/): `lockup-black.svg` and `lockup-white.svg` (the stone and the name), `wordmark-black.svg` and `wordmark-white.svg` (the name alone, where the stone is already shown next to it, as beside the app icon). A preview: `lockup-preview.png`.
- **Construction**, in the font's units (1440 to the em, x-height 600): the stone is 1009 high (1.68 x-heights) and centered on the x-height; 259 separate it from the name. Every gap between two letters is 85, the gap Afacad leaves between a and t.
- **The t** is redrawn from the font's own parts: the crossbar of the f, and the hook of the j turned left to right as its foot. Afacad's own t is a plain cross.
- **Space:** keep at least one x-height free around the logo. Never below 16 px high for the lockup.
- **Never** retype the name in Afacad to imitate the logo, stretch it, change the gap, or put the stone after the name.

## Outside the app

On the website, the App Store and social media, the brand is black and white: the logo in black on white (white on black in dark mode), and buttons in black with white text. The eight colors dress the rest, on white: illustrations, screenshots, the strata of a cut agate.

- **Backgrounds:** white, or black in dark mode. A color's background tone (Apricot's `#FFEBE4`, for example) behind an illustration in that color.
- **The icon:** always with its background and rounded corners, never below 16 px, with a margin of at least a quarter of its width around it. Where a square doesn't fit, the mark alone: in Apricot's three tones, or in black or white.
- **Text on Apricot:** white, bold or large only (3.1:1). For text in the color on white or on the background tone, use the core tone `#B73701` (5.9:1 on white, 5.1:1 on the background tone).
