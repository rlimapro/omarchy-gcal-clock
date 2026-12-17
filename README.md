# Google Calendar Clock for Omarchy

The Omarchy bar clock, with your Google Calendar in its calendar popup.

![Google Calendar Clock](preview.png)

- **Event dots on the month**: every day with something on it is marked in its calendar's Google color.
- **The day's agenda beside the calendar**: all-day and scheduled events with start time, duration, location or Meet, guest count and organizer. Click any day to see its events.
- **Now / up next**: today's current or next event, highlighted at the top of the agenda.
- **One-click Meet**: a small camera icon joins the call. Click an event to open it in Google Calendar.
- **Alerts before events start**: native Omarchy notifications at the event's own Google reminders (10 minutes before by default), with a **Join** action. They stay on screen until you close them, so one that arrives while you are away is still there when you come back. (Omarchy holds back notifications while a window is fullscreen; those go to the notification history.)
- Everything else is the Omarchy clock as you know it: same look, formats, keyboard shortcuts, year and life progress, and theme. It follows the Omarchy language (English and Portuguese included).

## Install

Add the plugin from the [Omarchy plugin marketplace](https://plugins.omarchy.org), or with:

```bash
omarchy plugin add https://github.com/rlimapro/omarchy-gcal-clock.git --enable
```

It **replaces Omarchy's clock in place** (`clonedFrom: "omarchy.clock"`), keeping your clock format and its spot on the bar. Disabling or removing the plugin puts Omarchy's clock back.

Then connect Google: click the clock and choose **Connect Google account**. A short guided setup opens in a terminal. It:

1. installs the dependencies with pacman (shows the packages and asks before installing),
2. opens the GNOME Online Accounts window so you can sign in to Google, and waits until you do,
3. fetches your events once.

You can also run it yourself, from the installed copy, at any time; it only does what is still missing:

```bash
~/.config/omarchy/plugins/io.github.rlimapro.gcal-clock/setup
```

## How sign-in works

There is no Google Cloud project to create and no API key to paste. The plugin signs in through **GNOME Online Accounts**, the same Google login GNOME and Fedora use. Because that app is verified by Google, it also works with **school and work Google accounts** that block unverified apps.

Access is read-only: the plugin reads your calendar list and events and never changes anything in your Google account.

## Switch or unlink accounts

The account the calendar shows is at the foot of the agenda. Click it to see every Google account in GNOME Online Accounts:

- **Click an account** to show its calendar instead (the choice is kept in `~/.local/state/omarchy/gcal/account`).
- **Unlink** (click twice to confirm) removes the account from GNOME Online Accounts on this computer. It does not touch your Google account; to also revoke access, remove "GNOME" at [myaccount.google.com/connections](https://myaccount.google.com/connections).
- **Add account** opens the GNOME Online Accounts window to sign in to another one.

## Dependencies

| Package | Why |
|---|---|
| `gnome-online-accounts` | Holds the Google sign-in and hands out access tokens |
| `gnome-online-accounts-gtk` | The small window where you add the Google account (no GNOME needed) |
| `python-gobject` | Lets the sync script ask GNOME Online Accounts for a token |

`setup` installs any that are missing.

## What runs in the background

While the widget is on the bar, it runs `bin/gcal-sync` once a minute:

- **Sync**: at most every 5 minutes it fetches the events shown in your Google Calendar, from two months back to eight months ahead, into `~/.cache/omarchy/gcal/events.json`.
- **Alerts**: it sends the notifications that are due and remembers them in `~/.local/state/omarchy/gcal/alerts.json` so each one fires once. Turn alerts off in the widget's settings ("Alert me before events start").

It only talks to `www.googleapis.com` over HTTPS. Opening the calendar also asks for a sync, which skips the network if the last one is recent.

## Remove

```bash
omarchy plugin remove io.github.rlimapro.gcal-clock
```

Omarchy's clock comes back on the bar with your format. To also delete the event cache first, run `~/.config/omarchy/plugins/io.github.rlimapro.gcal-clock/setup --uninstall`. The Google account stays in GNOME Online Accounts: remove it there (`gnome-online-accounts-gtk`) if you no longer want it linked. The dependencies are left installed; remove them with `sudo pacman -Rs gnome-online-accounts-gtk` if nothing else uses them.

## Troubleshooting

- **The calendar says "Connect your Google Calendar"**: the dependencies are missing or no Google account with Calendar switched on was found. Click the button to run the guided setup, or run `setup`.
- **"Your Google sign-in expired"**: click **Sign in again** and re-authenticate the account in the window that opens.
- **"Couldn't reach Google Calendar"**: you are offline or Google timed out. Your cached events stay visible and it retries every 5 minutes.
- **Check by hand**: `~/.config/omarchy/plugins/io.github.rlimapro.gcal-clock/bin/gcal-sync --force --no-alerts` prints any error.

## Credits

Built on [Omarchy](https://github.com/omacom/omarchy)'s own clock plugin (`omarchy.clock`, MIT License), so it looks and behaves like the rest of the shell.

## License

[MIT](LICENSE)
