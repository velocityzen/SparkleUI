# SparkleUI

SparkleUI shows [Sparkle](https://sparkle-project.org) updates in a quiet way. When Sparkle finds an update, its standard window opens and takes the focus. SparkleUI opens no window and takes no focus until the user asks to see the update.

An app shows an update in one of two ways, its presentation:

- In a window: a small pill in the app's window shows the step of the update, such as "Update Available: 1.3.0". A click on the pill opens a popover with the release notes and the buttons.
- In the menu bar: the menu bar icon turns gold. As the update arrives, a band of light crosses it three times. An item at the top of the menu opens a window with the release notes and the buttons.

The idea comes from the update notice of Ghostty. Mitchell Hashimoto describes it in [Vibing a Non-Trivial Ghostty Feature](https://mitchellh.com/writing/non-trivial-vibing).

## Requirements

SparkleUI needs macOS 26 and Sparkle 2.10.1 or later. The app's Info.plist must have the `SUFeedURL` and `SUPublicEDKey` keys of Sparkle.

## Add SparkleUI to an app

1. In Xcode, add the SparkleUI package to the app's project, and add the SparkleUI library to the app's target.
2. As the app starts, make one `Updates` object. Keep it for the life of the app.
3. Put the views of your presentation in the app, as the examples below show.

A menu bar app uses the `.menuBar` presentation:

```swift
import SparkleUI
import SwiftUI

@main
struct MyApp: App {
    @State private var updates = Updates(presentation: .menuBar)

    var body: some Scene {
        MenuBarExtra {
            UpdateStatusMenuItem(updates: updates)
            // The other items of the menu
            CheckForUpdatesButton(updates: updates)
        } label: {
            updates.menuBarIcon(NSImage(resource: .menuBarIcon))
        }
    }
}
```

While no update waits, `menuBarIcon(_:)` gives the icon as it is. The icon must be a template image, as menu bar icons are.

An app with a window uses the `.window` presentation:

```swift
@State private var updates = Updates(presentation: .window)

var body: some Scene {
    Window("My App", id: "main") {
        ContentView()
            .toolbar {
                UpdatePill(updates: updates)
            }
    }
    .commands {
        CommandGroup(after: .appInfo) {
            CheckForUpdatesButton(updates: updates)
        }
    }
}
```

Sometimes no pill is on the screen, for example after the user closes the window. Then the details that the user asks for open in a window of their own.

`Updates` also has the settings of Sparkle for a settings view: `automaticallyChecks`, `automaticallyDownloads` and `allowsAutomaticDownloads`, with `setAutomaticallyChecks(_:)` and `setAutomaticallyDownloads(_:)`.

## Release notes

The details show the release notes of the appcast item. Put the notes in the item's description, in Markdown:

```xml
<description sparkle:format="markdown"><![CDATA[
# What is new in My App 1.3.0

## New features

- Search finds text in notes

## Fixes

- The app opens faster
]]></description>
```

SparkleUI reads a `#` title, `##` sections and their list items. Each item keeps its inline Markdown, such as `code` and links. The reader accepts other Markdown too, because the notes come from the internet. Notes in HTML show as their text.

## When the details open

Only a request from the user opens the details:

- The user chooses Check for Updates….
- The user clicks the pill, or the update item of the menu.
- During an update, the user checks for updates again. Sparkle then brings the update to the front.

An update that Sparkle finds on its own schedule only changes the pill or the icon. If the user closes the details, an update that waits keeps waiting, and the icon keeps its shine. When the user installs an update, the app restarts into it as soon as it is ready. Sparkle can also download an update on its own. That update installs at the next quit of the app. Until then, the pill or the menu offers to restart the app for it.

## Try the views

Each step of an update has a SwiftUI preview in `UpdateSimulator.swift`, with sample release notes.

To try the steps in the app, start a Debug build of the app with the `-SparkleUISimulate` argument. Sparkle does not start, and SparkleUI plays the steps of an update:

```bash
open "My App.app" --args -SparkleUISimulate scheduled
```

These are the scenarios:

- `scheduled`: a scheduled check finds an update, and the icon or the pill shows it.
- `readyOnQuit`: Sparkle downloaded an update on its own, and it is ready.
- `permission`: Sparkle asks whether the app can check on its own.
- `userCheck`: the user checks and installs the update found.
- `upToDate`: the user checks, and the app is up to date.
- `failure`: the user checks, and the check fails.

In a simulation, Check for Updates… plays `userCheck`.

## Tests

The tests are property tests with [hegel-swift](https://github.com/velocityzen/hegel-swift). They need Swift 6.3. Run them from the package's folder:

```bash
swift test
```

The properties drive `Updates` with Sparkle's calls and the user's actions in any order. They make sure of these facts:

- Each answer that Sparkle waits for comes at most once.
- An action answers only its own step.
- Only a request from the user opens the details.
