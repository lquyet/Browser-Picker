# Browser Picker

A tiny macOS app that sits in place of your default browser. When any app opens a link
(e.g. "Sign in with Google"), it shows a picker with every browser **and every Chrome / Brave /
Edge / Vivaldi profile** (with the Google account email), so the link lands where the right account
is signed in.

## Install

```sh
./build.sh install      # builds, copies to /Applications, launches
```

On first launch, accept "Set as Default" (macOS asks you to confirm). Or later: menu bar icon →
*Set as Default Browser*, or System Settings → Desktop & Dock → Default web browser.

## Use

- Picker: click, or press `1`–`9`, or `↑`/`↓` + `↩`. `esc` cancels, `⌘C` copies the URL.
- "Remember" dropdown: auto-open this site, or every link from this app, in the chosen target next time.
- Hold `⌥` while clicking a link to force the picker even when a rule matches.

## Rules — `~/Library/Application Support/BrowserPicker/config.json`

```json
{
  "hidden": ["com.t3tools.t3code"],
  "hideMenuBarIcon": false,
  "rules": [
    { "sourceApp": "com.tinyspeck.slackmacgap", "target": "com.google.Chrome#Profile 5" },
    { "host": "*.atlassian.net",                "target": "com.google.Chrome#Default" },
    { "urlRegex": "github\\.com/my-org/",       "target": "com.brave.Browser" }
  ]
}
```

All conditions in a rule must match; first matching rule wins. Get target IDs from the menu
(*Copy Target IDs*) or `"/Applications/Browser Picker.app/Contents/MacOS/BrowserPicker" --list`.
Find an app's bundle ID with `osascript -e 'id of app "Slack"'`.
