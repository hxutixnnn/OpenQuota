# Updates

OpenQuota keeps itself up to date using [Sparkle](https://sparkle-project.org), the standard update
framework for Mac apps. Updates are downloaded from OpenQuota's own release feed and verified before
they install, so you always get a genuine, unmodified build.

## How it works

- **Automatic checks.** The app quietly checks for a new version in the background (about once an hour).
  By default the new version then downloads and installs itself (see below). Turn **Install
  Automatically** off and an **Update Available** banner appears at the top of the popover instead of a
  window popping up behind your other apps. Click **Install Update** to open the update window (release
  notes, download, install) front and center. The banner's close button snoozes it; it comes back the
  next time the app finds the update.
- **Background installs.** **Install Automatically** is on by default. When it is on, a found
  update downloads silently and installs itself as soon as it is ready, then relaunches OpenQuota, so
  there is no window, banner, or prompt. Updates that need your attention first — major upgrades,
  informational releases, and critical updates — still ask. With this switch off, updates wait for you
  via the banner and the update window instead.
- **Manual check.** Open **Settings → Updates** and click **Check for Updates…** at any time.
  For both manual checks and banner installs, OpenQuota brings itself to the foreground before opening
  Sparkle so the update window doesn't get buried behind another app. Because OpenQuota normally lives
  only in the menu bar, it briefly shows a Dock icon for the update session, then hides again.
- **Turn it off.** The **Check Automatically** switch in **Settings → Updates** stops the
  background checks. You can still check manually. Turn off **Install Automatically** to keep the
  automatic checks but choose when to install.

## Beta updates

**Settings → Updates → Beta Updates** opts you into pre-release builds before they ship to
everyone. Turn it off to go back to stable-only; you'll stay on your current version until the next
stable release catches up.

Everyone always receives stable releases — the beta option only *adds* pre-release builds on top.

## Where updates come from

Update builds are published on OpenQuota's GitHub releases, and the list of available versions (the
"appcast") is served from
`https://raw.githubusercontent.com/hxutixnnn/OpenQuota/v0.7.16-patches/feed/appcast.xml`. Every
download carries OpenQuota's own EdDSA signature, and the app verifies it against the
`SUPublicEDKey` baked into the build before installing anything, so a tampered or replaced archive is
refused. The signature, not Apple notarization, is what protects the download here: these builds are
signed with a development certificate, not notarized.

Release versions are the date of the cut: `YYYY.M.D` with no zero padding (for example `2026.12.5`).
A second release on the same day appends `.N` to the build number (`2026.12.5.1`); the version shown
in the UI stays at three parts.

Check for Updates works in builds from **0.7.20** onward, the first release that ships the feed URL.
Earlier builds carry no feed and cannot check, so move to 0.7.20 once by hand. Only the app built for
the real bundle id (`com.hxutixnnn.openquota`) carries a feed; the in-place developer build
(`…openquota.dev`) stays feedless on purpose, so a local build is never replaced by a published
release mid-work.

Background installs are in builds from the second `2026.12.5` release (`2026.12.5.1`) onward.
Earlier copies need one manual update first; from then on updates can install themselves.
Installing a background update immediately, with the relaunch, starts with `2026.12.6.1`; copies
before it install the update the next time they quit.
