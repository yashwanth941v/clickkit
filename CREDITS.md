# Credits and third-party notices

ClickKit is free software under the GNU General Public License v3.0 (see
`LICENSE`). It adapts code from two GPL-3.0 projects, with thanks:

## MiddleClick

- Repository: https://github.com/artginzburg/MiddleClick
- Created by Clément Beffa; fixed by Alex Galonsky and Carlos E. Hernandez;
  revived by Pascâl Hartmann; maintained by Arthur Ginzburg and contributors.
- License: GNU General Public License v3.0.

Adapted for ClickKit in 2026:

- MultitouchSupport device/frame plumbing and the touch-frame pipeline
  (`Sources/Multitouch.swift`, `Sources/TouchMonitor.swift`)
- Finger-count recognition for two-finger right click and three-finger middle
  click (`Sources/TouchMonitor.swift`)
- In-place event rewriting from a normal click to a right or middle click
  (`Sources/ClickTap.swift`)
- Session-switch restart workaround (`Sources/Engine.swift`)

## MiddleQuit

- Repository: https://github.com/LoopyDev/MiddleQuit
- Copyright (C) 2025-2026 LoopyDev (Mat Trocha).
- License: GNU General Public License v3.0 or later.

Adapted for ClickKit in 2026:

- Dock-tile middle-click quit/force quit and the conservative Dock item lookup
  (`Sources/DockQuit.swift`)
- Closing Finder windows from Finder's Dock tile (`Sources/DockQuit.swift`)
- Per-contact three-finger tap recognizer (`Sources/TouchMonitor.swift`)

ClickKit uses its own name, icon, panel, and implementation. No MiddleClick or
MiddleQuit branding is used, and ClickKit is not affiliated with or endorsed by
either project.

## Original ClickKit work

The two-finger right-click feature, Magic Mouse edge safe area, macOS 27
Running in Background Dock stop, trackpad three-finger tap, device
classification, conflict detection, SwiftUI panel and menu, Icon Composer
icon, lifecycle and self-healing code, build and verification scripts were
written for ClickKit.

ClickKit is free software under GPL-3.0. If you distribute binaries, keep the
source available under GPL-3.0 and preserve the notices in `LICENSE`, this
file, `README.md`, and the source headers.
