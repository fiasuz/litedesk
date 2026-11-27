---
version: 1
slug: "macos-litedesk-views-homeview-swift"
primary_target: "macos/LiteDesk/Views/HomeView.swift"
related_targets: ["macos/LiteDesk/Views/ViewerRemoteView.swift","windows/LiteDesk/Views/HomeView.xaml","windows/LiteDesk/Views/ViewerView.xaml"]
---

# LiteDesk desktop app (macOS SwiftUI + Windows WPF)

Scope: the native app's home screen (my address + connect), the incoming-request approval card, and the active-session screen (toolbar + monitoring sidebar). Mode: Operate.
Audience: the helper connecting out and the helped person approving; the receiving side may be non-technical. Task: copy/share own address, paste someone's address and connect, approve or decline an incoming request, watch and end a session.
States: address preparing / ready / tunnel failed; viewer connected to me (ping, FPS); screen-recording relaunch needed; connect error; connecting; incoming request; live session.
Constraints: structure, behaviour, protocol and copy stay; uz/ru/en incl. Cyrillic; no new dependencies (bundled OFL fonts are assets). Windows code cannot be built on this Mac.
User choices: both platforms, macOS first; world toned for work (minimal tilt and doodles); bundle Shantell Sans, Golos Text, JetBrains Mono.
Product truth: landing/PRODUCT.md governs the app too (no separate app PRODUCT.md). Language switch keeps the app's own order UZ/RU/EN (AppLanguage enum order on both platforms; Windows maps list index to it), not the landing's EN/RU/UZ.

## Direction contract

THESIS: The app is the same notebook page the landing promised: the address you send and the yes you give are written in marker on squared paper. Refuses the grey/navy remote-tool console with hairline panels.

OWN-WORLD: Landing DESIGN.md unchanged: paper + 24px grid + pink margin rule, Marker Black structure, yellow/pink/teal highlighters, wobbly sketch boxes with a second offset stroke, Shantell for titles/buttons/labels, Golos for sentences, JetBrains Mono only for addresses. Operate translation: no rotations on panels, one yellow action per work panel, numbers in Golos tabular.

STORY: The person sees their address on a teal swipe and copies it in one click, or pastes someone else's and connects; when someone asks in, a sketched card with a waiting mascot asks for a yes; in session, a quiet strip shows ping, FPS, time and End session.

FIRST VIEWPORT: Header: mascot (mood = host state) + swoosh wordmark left, EN/RU/UZ switch right. Below, two equal sketch panels: left My address (Mono address on teal swipe, yellow Copy, white Share, small New address), right Connect (sketch input, full-width yellow Connect, hint).

FORM: inherited landing world (seed dfac0e36, hand-drawn zine); no new roll, structure pinned by the user. Signature move: the cursor mascot reports host state (wait/idle/happy/wow) in the header and on the approval card; Copy draws a check in place of its icon. Motion: 150-250ms press/hover nudges and mood swaps only; none under reduced motion.

FINISH: unreviewed and undocumented is unfinished; this build ends with the finish review, the verdict, DESIGN.md, and every shipping raster carrying its provenance
