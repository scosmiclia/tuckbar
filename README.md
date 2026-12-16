# Tuckbar

A native macOS menu bar companion and an experimental design for a grouped app launcher.

## Try the prototype

With macOS 14 or later and Swift 6 installed, run `swift run Tuckbar`.
Click the split rectangle in the menu bar and select a running app to bring it forward.
Choose **Quit Tuckbar** to exit. The prototype leaves the system Dock and menu bar settings untouched.

The app reads the list of running apps in memory. It has no third-party dependencies, network requests, telemetry, or persistent app history.

## Design direction

- **Launcher** — keep draggable groups on the left and running apps on the right. Let people order both groups and their contents directly.
- **Menu bar** — keep native application menus, privacy indicators, and Control Center. Show details on demand in one compact panel.
- **Workspaces** — offer keyboard shortcuts to open sets of apps without taking over window management.
- **Appearance** — follow system colors, accessibility preferences, and display changes.

These are planned features. The current build only switches between running apps.

## Contributing

Use synthetic examples and review [the publication checklist](CONTRIBUTING.md) before opening an issue or pull request.
