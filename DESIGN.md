---
name: LiteDesk (desktop app)
description: The landing's squared-notebook world, held steady for a working remote-desktop window on macOS and Windows.
colors:
  paper: "#fbfcfd"
  grid: "#dbe6f1"
  margin: "#f2a3b8"
  sheet: "#ffffff"
  ink: "#141414"
  ink-soft: "#3a3a3a"
  ink-mute: "#565656"
  yellow: "#ffe84d"
  pink: "#ff6fae"
  pink-ink: "#c21d61"
  teal: "#2dd4bf"
  teal-ink: "#0b6e62"
typography:
  wordmark:
    fontFamily: "Shantell Sans Informal, Comic Sans MS, system-ui, sans-serif"
    fontSize: "26px"
    fontWeight: 800
  title:
    fontFamily: "Shantell Sans Informal, Comic Sans MS, system-ui, sans-serif"
    fontSize: "21px"
    fontWeight: 800
  button:
    fontFamily: "Shantell Sans Informal, Comic Sans MS, system-ui, sans-serif"
    fontSize: "16px"
    fontWeight: 700
  button-small:
    fontFamily: "Shantell Sans Informal, Comic Sans MS, system-ui, sans-serif"
    fontSize: "13.5px"
    fontWeight: 600
  label:
    fontFamily: "Shantell Sans Informal, Comic Sans MS, system-ui, sans-serif"
    fontSize: "14px"
    fontWeight: 600
  body:
    fontFamily: "Golos Text, system-ui, sans-serif"
    fontSize: "13.5px"
    fontWeight: 400
  body-small:
    fontFamily: "Golos Text, system-ui, sans-serif"
    fontSize: "12.5px"
    fontWeight: 400
  metric:
    fontFamily: "Golos Text, system-ui, sans-serif"
    fontSize: "13.5px"
    fontWeight: 600
    fontFeature: "\"tnum\" 1"
  code:
    fontFamily: "JetBrains Mono, ui-monospace, monospace"
    fontSize: "19px"
    fontWeight: 600
  code-input:
    fontFamily: "JetBrains Mono, ui-monospace, monospace"
    fontSize: "16px"
    fontWeight: 400
rounded:
  sketch: "255px 14px 225px 14px / 14px 225px 14px 255px"
  sketch-alt: "14px 240px 18px 200px / 200px 18px 240px 14px"
  dot: "9999px"
spacing:
  cell: "24px"
  margin-x: "32px"
  panel: "26px"
  panel-gap: "26px"
  modal: "28px"
  stack: "20px"
components:
  button-primary:
    backgroundColor: "{colors.yellow}"
    textColor: "{colors.ink}"
    typography: "{typography.button}"
    rounded: "{rounded.sketch}"
    padding: "11px 20px"
  button-secondary:
    backgroundColor: "{colors.sheet}"
    textColor: "{colors.ink}"
    typography: "{typography.button}"
    rounded: "{rounded.sketch-alt}"
    padding: "11px 20px"
  button-small:
    backgroundColor: "{colors.sheet}"
    textColor: "{colors.ink}"
    typography: "{typography.button-small}"
    rounded: "{rounded.sketch}"
    padding: "6px 12px"
  button-end-session:
    backgroundColor: "{colors.sheet}"
    textColor: "{colors.pink-ink}"
    typography: "{typography.button-small}"
    rounded: "{rounded.sketch}"
    padding: "6px 12px"
  card-panel:
    backgroundColor: "{colors.sheet}"
    textColor: "{colors.ink}"
    rounded: "{rounded.sketch}"
    padding: "{spacing.panel}"
  card-request:
    backgroundColor: "{colors.sheet}"
    textColor: "{colors.ink}"
    rounded: "{rounded.sketch}"
    padding: "{spacing.modal}"
    width: "400px"
  input-address:
    backgroundColor: "{colors.sheet}"
    textColor: "{colors.ink}"
    typography: "{typography.code-input}"
    rounded: "{rounded.sketch-alt}"
    padding: "11px 14px"
  lang-toggle-active:
    textColor: "{colors.ink}"
    typography: "{typography.button-small}"
    padding: "4px 6px"
  live-dot:
    backgroundColor: "{colors.teal}"
    rounded: "{rounded.dot}"
    size: "12px"
  session-strip:
    backgroundColor: "{colors.sheet}"
    textColor: "{colors.ink}"
    height: "52px"
    padding: "0 18px"
  monitor-sidebar:
    backgroundColor: "{colors.paper}"
    textColor: "{colors.ink}"
    width: "260px"
    padding: "20px"
  sparkline-box:
    backgroundColor: "{colors.sheet}"
    rounded: "{rounded.sketch}"
    height: "60px"
    padding: "8px 10px"
---

# Design System: LiteDesk (desktop app)

## Overview

**Creative North Star: "The Family Tech Person's Notebook Page, Kept Open on the Desk"**

This system inherits the landing's world wholesale; `/landing/DESIGN.md` is its authority, and this file records how that world was translated for an Operate surface in the native macOS (SwiftUI) and Windows (WPF) clients. The window is the same squared notebook page: near-white paper with a pale blue 24px grid and a pink margin rule, Marker Black boxes drawn around everything, three highlighters marking what matters. The address you send sits on a teal swipe, the yes you give is a yellow box, and the cursor mascot in the header shows what the hosting side is doing.

The translation is about holding still. The landing tilts, scribbles, and draws itself on as you scroll; the app is something people work in for minutes at a time, so panels never rotate, type sizes are fixed points instead of fluid clamps, there is exactly one yellow action per work panel, and motion is limited to 150-250ms press and hover nudges, the Copy check drawing in, and mascot mood swaps. The doodle vocabulary is reduced to what a working window needs: six 24px icons, the swoosh, the swipe, dashed and wavy rules, and the mascot.

The macOS client is the verified reference. The Windows client mirrors the same tokens and drawn components (`Views/Notebook.cs`, `App.xaml`) but has not been compiled or rendered; treat its fidelity as unverified until it is built and screenshotted.

**Key Characteristics:**
- Squared-notebook paper (24px grid, 2px pink margin rule at 32px from the left) behind the home screen and the monitoring sidebar.
- Two equal-height sketch panels on the home screen, alternating sketch and sketch-alt corners, each with the second offset pen stroke.
- Fixed point sizes from bundled static font instances; no fluid or Dynamic Type scaling.
- One yellow action per work panel; secondary actions are white sheets with the same drawn outline.
- The cursor mascot's mood reports host state in the header and on the approval card.
- Numbers in Golos Text with tabular figures; JetBrains Mono only for connection addresses.

## Colors

The landing palette, unchanged: black marker on white squared paper, three highlighters, and two ink-strength companions for text and focus.

### Primary
- **Marker Black** (ink): every box outline, second stroke, doodle icon, the wavy session rule, the sidebar divider, the ping sparkline, and all primary text.
- **Highlighter Yellow** (yellow): the one recommended action per panel (Copy, Connect, Allow) and the swipe under the active language code.

### Secondary
- **Highlighter Pink** (pink): the mascot's open mouth in the happy mood only.
- **Pen Raspberry** (pink-ink): every error line, the screen-recording relaunch note, and the End session label and cross icon.

### Tertiary
- **Highlighter Teal** (teal): swipes behind connection addresses and the "connected" badge, the swoosh under the wordmark and the Monitoring title, the live dot fill, the mascot's offset outline.
- **Deep Teal Pen** (teal-ink): the dashed keyboard focus outline, the FPS sparkline stroke, and the app-wide control tint.

### Neutral
- **Notebook Paper** (paper): window ground beneath the grid; also the 82% wash behind the approval card.
- **Grid Blue** (grid): the 1px ruling, every 24px.
- **Margin Pink** (margin): the 2px margin rule; on macOS it starts two cells (48px) down so the title bar stays clear.
- **Sheet White** (sheet): fill inside panels, buttons, the address input, sparkline boxes, and the session strip.
- **Soft Ink** (ink-soft): panel subtitles and the approval card message.
- **Faded Ink** (ink-mute): field labels, metric labels, the input placeholder, hints, the "preparing address" line, inactive language codes.

### Named Rules
**The Three Highlighters Rule.** Inherited from the landing: yellow, pink, and teal (plus pink-ink and teal-ink) are the only chromatic colors. The remote screen's own black letterbox is the one exception, because it frames someone else's pixels.

**The Highlighter Is Not Ink Rule.** Inherited: teal and highlighter pink are fills and strokes, never text. Text on any swipe is Marker Black; pink text is always Pen Raspberry.

**The One Yellow Per Panel Rule.** Each work panel (My address, Connect, the approval card) carries exactly one yellow-filled button. Its partner (Share, Decline) is a white sheet with the sketch-alt outline; small utility buttons are never yellow.

## Typography

**Display Font:** Shantell Sans, informal cut (with Comic Sans MS, system-ui fallback)
**Body Font:** Golos Text (with system-ui fallback)
**Label/Mono Font:** JetBrains Mono, only for connection addresses

**Character:** Shantell is the marker hand for titles, buttons, labels, and the wordmark; Golos is the printed voice for every sentence and every number. All three families ship inside the app as static OFL instances (Shantell Informal SemiBold/Bold/ExtraBold, Golos Regular/Medium/SemiBold, JetBrains Mono Regular/SemiBold), so the landing's INFM/BNCE axis settings are baked into the files rather than set at runtime. Cyrillic is covered for ru and uz.

### Hierarchy
- **Wordmark** (Shantell 800, 26px): "LiteDesk" in the header, always over the teal swoosh.
- **Title** (Shantell 800, 21px): work-panel titles; 22px on the approval card, 19px for the Monitoring sidebar title. Wraps freely (long ru/uz titles take two lines).
- **Button** (Shantell 700, 16px): primary and secondary button labels.
- **Button small / language code** (Shantell 600, 13.5px; codes at 700): New address, Relaunch, End session, the UZ/RU/EN switch.
- **Label** (Shantell 600, 14px, Faded Ink): field labels above values and inputs, sparkline titles; metric labels drop to 13px.
- **Body** (Golos 400, 13.5px, Soft Ink): panel subtitles; 14px for the approval message and the preparing-address line.
- **Body small** (Golos 400, 12.5-13px, Faded Ink): the connect hint and sidebar stat rows.
- **Error** (Golos 500, 13-13.5px, Pen Raspberry): connect errors, tunnel failure, the relaunch note.
- **Metric** (Golos 600, 13.5px, tabular figures): ping, FPS, elapsed time, traffic; 16px for sidebar headline values.
- **Code** (JetBrains Mono 600, 19px): the user's own address; 15px on the approval card, 13.5px in the session strip. The address input uses Mono 400 at 16px, placeholder included.

### Named Rules
**The Fixed Scale Rule.** Every size is a fixed point value from the hierarchy above, set through the static font helpers (`Font.marker / .prose / .address` on macOS, the `MarkerFont / ProseFont / AddressFont` families on Windows). No fluid clamps, no system text styles, no system font fallback in shipped views.

**The Marker Speaks, Print Explains Rule.** Inherited: Shantell for anything a person would scribble, Golos for sentences. Numbers are Golos with tabular figures, never Shantell and never Mono.

**The Mono Is Evidence Rule.** Inherited: JetBrains Mono appears only for connection addresses (shown, requested, or typed).

## Layout

The home screen is one centered column capped at 1040px, inset 60px from the left (the 32px margin rule plus 28px) and 32px from the right. A header row (mascot, wordmark, language switch on the far right) sits above two equal-width, equal-height work panels with a 26px gap; panel height is synced so a growing panel (ping/FPS appearing) never leaves its neighbour short. Inside a panel, groups stack at 20px, label-to-value at 10px. Content is vertically centred in tall windows and scrolls in short ones.

At narrow widths (macOS minimum 760x560, Windows 700x500) panels stay side by side; inside them, rows fall back to stacks instead of truncating: the New address button drops under its label, Copy and Share stack, and long addresses wrap (see Components).

The session screen replaces the home screen: a 52px Sheet White strip across the top, the remote surface below it on black, and on macOS a fixed 260px monitoring sidebar on gridded paper (no margin rule) divided from the surface by a 2.5px Marker Black line.

### Named Rules
**The Still Page Rule.** Panels, cards, and the approval modal never rotate. The only tilt in the app is the landing's -0.6deg hover lean on primary and secondary buttons.

## Elevation & Depth

Inherited without change: no blurred shadows, no tonal layering. Depth is a second, thinner (1.5px) Marker Black outline offset down and right with its own mirrored corner wobble, drawn behind panels, the approval card, and primary/secondary buttons.

### Shadow Vocabulary
- **Second stroke, rest** (1.5px ink, inset 3px top / 3px left, outset 5px right / 6px bottom): panels, approval card, buttons at rest.
- **Second stroke, lifted** (inset 5px / 5px, outset 8px / 9px): button hover, with a (-1px, -2px) lift and -0.6deg tilt.
- **Second stroke, pressed** (inset 1px / 1px, outset 2px / 3px): button press, with a 2px push down-right.

### Named Rules
**The Drawn Depth Rule.** Inherited: depth is always a second pen line. Small controls (small buttons, the language switch, the address input, sparkline boxes) stay single-stroke at 2-2.5px.

**The Paper Wash Rule.** The modal scrim is Notebook Paper at 82% opacity over the page, never a dark dim or blur; the grid and panels fade behind it and the approval card stays the only full-ink object.

## Shapes

No rectangle is true. Boxes use the landing's asymmetric elliptical corner radii (sketch and sketch-alt), clamped the way a browser clamps `border-radius`, on a 2.5px ink border (2px for small controls). Each variant has a matching echo shape for its second stroke. The left panel and primary/small buttons use sketch; the right panel, secondary buttons, and the address input use sketch-alt; the two sparkline boxes alternate. The live dot is the only true circle (12px, teal fill, 2px ink ring). Rules are either a 2px dashed ink line at 25% opacity (5/6 dash) or a wavy 2px ink pen line (46px wavelength, 1.6px amplitude). Doodle icons are the landing's 24px-grid paths stroked at about 2.2px with round caps and joins, in the current text color.

## Components

### Buttons
A box drawn around a word, as on the landing, sized for a working window.
- **Shape:** sketch radius (sketch-alt for secondary), 2.5px ink border, second stroke.
- **Primary:** Highlighter Yellow fill, Marker Black Shantell 700 16px, 11px by 20px padding, an 18px doodle icon beside the label (copy, arrow). Connect runs full panel width.
- **Secondary:** Sheet White fill, sketch-alt outline; Share and Decline.
- **Hover / Press:** lift (-1, -2) with -0.6deg tilt over 0.22s ease-out while the second stroke spreads; press pushes (2, 2) over 0.18s and the stroke tucks in. No motion under Reduce Motion. Disabled is 40% opacity at rest.
- **Small:** single 2px stroke, Sheet White, Shantell 600 13.5px, 6px by 12px; New address (refresh icon), Relaunch, End session (cross icon, label and icon in Pen Raspberry).
- **Copy feedback:** on copy the copy icon is replaced by the check doodle drawing itself in over 0.45s, reverting after 1.6s.

### Chips
- **Language switch:** one single-stroke sheet box holding UZ / RU / EN in the app's own order; the active code sits on a yellow swipe in Marker Black, inactive codes in Faded Ink.
- **Connected badge:** live dot plus "connected" in Shantell 700 15px on a teal swipe, followed by Ping and FPS metric readouts.

### Cards / Containers
- **Work panel:** Sheet White, sketch or sketch-alt, 2.5px ink plus second stroke, 26px padding, title + subtitle at the top.
- **Approval card:** 400px wide, 28px padding, sketch radius, over the paper wash; the waiting mascot (52px) perches on its top-right corner. Title, message, the requester's address on a teal swipe, then Decline (secondary) and Allow (primary) right-aligned; Escape declines.

### Inputs / Fields
- **Address input:** single 2.5px stroke, sketch-alt, Sheet White, JetBrains Mono 400 16px with an example-address placeholder in Faded Ink; Return submits.
- **Focus:** the dashed focus mark (below). Errors appear beneath as a Pen Raspberry line, not as a red border.

### Focus
**The Dashed Teal Focus Rule.** Keyboard focus on every control is a 2.5px dashed Deep Teal Pen outline (6 on / 4 off), 7px outside the control, 8px corner radius. The system focus ring is switched off where the platform allows.

### Connection Address (signature)
The address is JetBrains Mono 600 in Marker Black on a teal swipe. It is split after every hyphen or dot and laid out like words, so a long address wraps only at its own separators and every line carries its own swipe (segments overlap 8px so a single line reads as one continuous swipe). Screen readers get the whole address as one label.

### Cursor Mascot (signature)
The landing's pointer, drawn natively. In the header (58px) its mood reports host state: wait while the address is being prepared, idle once it is ready, happy while someone is viewing this screen, wow when the tunnel fails or a connection request arrives. On the approval card it is always wait. Mood changes cross-fade over 0.2s (instant under Reduce Motion).

### Session Strip
A 52px Sheet White bar above the remote screen, closed at the bottom by the wavy ink rule: live dot, the connected host in Mono 13.5px (middle-truncated), then Ping, FPS, and elapsed Time readouts, then the small End session button.

### Monitoring Sidebar
260px of gridded paper beside the remote screen (macOS only so far): the Monitoring title over the teal swoosh, then Ping and FPS sparkline graphs, each a label/value row above a 60px single-stroke sketch box holding a 2.2px round-capped line (ping in ink, FPS in Deep Teal Pen), then a dashed rule and Golos stat rows.

## Do's and Don'ts

### Do:
- **Do** keep the 24px grid visible behind the home screen and sidebar, with the 2px pink margin rule on the home screen.
- **Do** draw every container and button with the sketch or sketch-alt radius and a 2.5px ink border, alternating between neighbours.
- **Do** give each work panel exactly one yellow action and make its partner a white sheet.
- **Do** set type from the bundled static instances at the fixed sizes in the hierarchy.
- **Do** show numbers in Golos with tabular figures and addresses in JetBrains Mono on a teal swipe, wrapping per hyphen segment.
- **Do** let the mascot's mood carry host state, and use the dashed Deep Teal Pen outline for every keyboard focus.
- **Do** keep motion to 150-250ms press/hover nudges, the drawn Copy check, and mood cross-fades, all switched off under Reduce Motion.

### Don't:
- **Don't** rotate panels, cards, or the approval modal.
- **Don't** dim the window with black or blur behind a modal; wash it with paper.
- **Don't** introduce blue, navy, purple, gradients, glass, or blurred shadows.
- **Don't** use teal or highlighter pink as text, or put a second yellow button in a panel.
- **Don't** use JetBrains Mono for numbers, versions, or anything but connection addresses.
- **Don't** fall back to system fonts or system text styles in shipped views.
- **Don't** use true rectangles or straight hairline dividers; lines dash or wobble.
- **Don't** add a dark mode; the world is paper.
