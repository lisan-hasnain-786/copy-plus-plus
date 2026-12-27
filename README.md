# copy++

A clipboard history for the Mac menu bar, built for VoiceOver and keyboard use first.

copy++ keeps everything you copy, text and images, and lets you put any of it back on the clipboard.

## Install

Download `copy++-1.0.dmg` from the [latest release](https://github.com/lisan-hasnain-786/copy-plus-plus/releases/latest), open it, and drag copy++ to Applications. It runs on macOS 14 or later, on Apple silicon and Intel.

The app is ad hoc signed, not notarized, so the first launch is blocked. Open System Settings, go to Privacy & Security, find the message about copy++ and choose Open Anyway.

## Use it

- **Menu bar:** click copy++ (VoiceOver: Control Option M twice, or find "copy++" in the menu extras). The nine most recent items are listed. Choose one, or press Command 1 to 9, to copy it again.
- **History window:** press the global shortcut (Control Shift V by default) from any app. Focus lands on the newest item.
  - Up and Down Arrow move through items. VoiceOver reads the content first, then the app it came from and how long ago.
  - Return or Space copies the selected item. VO Space does the same, and the VoiceOver actions rotor has Copy and Delete.
  - Delete removes an item. Escape closes the window and returns you to the app you were in.
  - Tab or Command F moves to search. Typing filters the list and VoiceOver announces the match count. Down Arrow or Return jumps back to the list.
- **Dark mode:** toggle it from the menu bar menu, the history window or Settings.
- **Custom shortcut:** Settings, then the "Open history shortcut" button. Press it, then press your new combination. Escape cancels. copy++ refuses combinations with no Command, Control or Option, blocks Control Option because VoiceOver uses it, refuses shortcuts that apps need for copying, pasting and the like, and tells you if macOS refuses the one you chose.

## Privacy

History is saved to `~/Library/Application Support/copy++`, readable only by your user account. Items that password managers mark as concealed or transient are skipped by default (Settings can change this).

## Build

Needs macOS 14 or later.

**Xcode:** open `CopyPlusPlus.xcodeproj`, choose the copy++ scheme and My Mac, then Run (Command R). The Debug build prints a trace to Xcode's console. To run the built-in self-test (it copies an item back, toggles dark mode, sets and restores a shortcut, and opens both windows), enable the `--self-test` argument in the copy++ scheme's Run settings.

**Command line:** `./build.sh` builds a release with Swift Package Manager, signs it with your Apple Development identity (or ad hoc), installs `/Applications/copy++.app` and launches it. Put `BUNDLE_ID=com.you.copyplusplus` in `.local-build-env` to set your own bundle ID.
