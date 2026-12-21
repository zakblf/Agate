# Agate privacy policy

*Last updated: December 20, 2026* · [Version française](PRIVACY.fr.md)

Agate is a notes app for Mac and iPhone. It is built so that your notes stay yours: they live in your own files, and Agate has no server, no account and no analytics.

## In short

- **We collect no data.** Agate sends nothing about you or your notes to us or to anyone else.
- **No tracking, no ads, no analytics.** Agate contains no third-party analytics, advertising or tracking code.
- **Your notes are files you own**, in the folder you choose: on your device or in your iCloud Drive.

## Where your notes are stored

Your notes, bases and attachments are ordinary files (Markdown, JSON, images, PDFs) in the folder you pick, called a vault. If that folder is in iCloud Drive, Apple stores and syncs it under your Apple Account, as for any other file in iCloud Drive. Apple's privacy policy applies to that service. We have no access to it.

Agate also keeps a few things on your device only, in its own app folders: a search index of your vault, earlier versions of notes for its history, a cache of images and your settings. They never leave your device, except as part of a device backup you make (iCloud Backup or a Mac backup).

## Encryption

You can lock a note, a file or a whole base. Locked content is encrypted on your device with AES-256-GCM before it is written to disk. The vault's key is kept in your device's keychain, behind Face ID, Touch ID or your passcode, and never leaves the device. A 24-word recovery key is shown to you once: keep it safe, because without it no one, including us, can recover locked content on a new device.

Some details stay readable so the app can list and sort your notes: the title and properties of a locked note, and the name, icon and color of a locked base. To hide a note's title and properties too, lock its whole base. Locking a note that was saved unencrypted before does not erase its earlier copies (iCloud versions, Time Machine, snapshots). The earlier versions Agate itself keeps on that device for the note's history are encrypted with it.

Face ID and Touch ID are handled by Apple's system: Agate only learns whether you were recognized, never your face or fingerprint.

## When Agate connects to the internet

Agate works without an internet connection. It connects only in these cases, and only to the sites involved:

- **Sharing a web page to Agate** (Share extension on iPhone): Agate downloads the page you shared to read its title, description and image.
- **Images from the web in your notes**, if you turn this option on in Settings: Agate downloads them from the sites they come from, and keeps a copy in its cache.
- **Links you open** in your notes open in your browser.

These sites receive what any browser sends when it loads a page, such as your IP address. Their own privacy policies apply.

## Crash reports

Your device can give Agate reports about crashes and hangs (Apple's MetricKit). Agate keeps them on your device only. You can look at them, share them yourself or delete them in Settings. If you allow it in your device's settings, Apple may also share anonymous crash data with developers through the App Store.

## Children

Agate collects no data from anyone, including children.

## Changes

If this policy changes, the new version will be published here with its date.

## Contact

For any question about privacy in Agate: [agate@belfaida.com](mailto:agate@belfaida.com).
