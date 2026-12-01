# RemoteAISync Brand Specification

## Source Assets

- Current transparent product mark: `assets/branding/remoteaisync_icon_selected_transparent.svg` (white strokes on a transparent background; the selected source for repository documentation).
- Documentation mark for light backgrounds: `docs/assets/remoteaisync-logo.svg` (the same mark on an ink backing plate). README uses GitHub's theme-aware `picture` element so the mark remains visible in both themes.
- Documentation Agent marks: `docs/assets/agents/` (original marks from `assets/agents/`, with light backing plates for contrast).
- Current Windows UI: `docs/assets/desktop-host-overview.png`, `docs/assets/desktop-agent-status.png`, and `docs/assets/desktop-relay-overview.png`; documentation copies from `.video/hostscreen/`.
- Current mobile Web UI: `docs/assets/phone/`; documentation copies from `.video/clientscreen/`. These captures show the Web client in a mobile browser, not the native Android app.
- Screenshot handling: crop mobile browser/system chrome, redact pairing information in public copies, and keep original captures untouched. The [UI tour](docs/界面导览.md) explains each screen.
- Product capabilities and deployment facts: `README.md`, `README.en.md`, `docs/全链路启动指南.md`, and `deploy/ubuntu/README.md`.

## Visual Tokens

- Ink: `#17181D`, matching the app icon background.
- Paper: `#F7F8FA`, matching the icon foreground and product surfaces.
- Neutral scale: white, cool light gray, graphite, and ink. Avoid introducing a second dominant hue.
- Status accent: low-saturation sage green, derived from online indicators in the real desktop UI; reserve it for connected/healthy states.
- Display type: Manrope for Latin headlines; Noto Sans SC for Chinese; a system CJK fallback; a monospace stack for commands and endpoints.
- Spacing: 8px base; section rhythm uses 24/40/64px increments.
- Corners: 12px controls and 20px large media surfaces, consistent with the app's rounded panels.
- Motion: restrained opacity and transform transitions, route-line movement, and content crossfades. Honor `prefers-reduced-motion`.

## Voice

- Direct, technically clear, and self-hosting first.
- Explain the LAN, direct WSS, and relay choices without claiming end-to-end encryption.
- Do not invent adoption figures, performance claims, testimonials, or capabilities that are not implemented.
