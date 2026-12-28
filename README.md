<a id="top"></a>

<div align="center">

<img src="docs/icon.png" alt="Tally icon" width="96" height="96">

# Tally

**Your spending, logged by itself: an Android app that turns bank notification emails in Gmail into an expense log, parsed on your phone.**

[![CI](https://github.com/Jiiooo/tally/actions/workflows/ci.yml/badge.svg)](https://github.com/Jiiooo/tally/actions/workflows/ci.yml)
[![Latest release](https://img.shields.io/github/v/release/Jiiooo/tally-site?logo=android&logoColor=white&label=APK&color=3DDC84)](https://jiiooo.github.io/tally-site/unduh.html)
![Android 7+](https://img.shields.io/badge/Android-7%2B%20(64--bit)-3DDC84?logo=android&logoColor=white)
![Flutter](https://img.shields.io/badge/Flutter-3.47-02569B?logo=flutter&logoColor=white)
![Dart](https://img.shields.io/badge/Dart-3.13-0175C2?logo=dart&logoColor=white)
![Supabase](https://img.shields.io/badge/Supabase-Auth%20%7C%20Postgres%20%7C%20RLS-3ECF8E?logo=supabase&logoColor=white)
[![License: MIT](https://img.shields.io/badge/License-MIT-yellow.svg)](LICENSE)
![Last commit](https://img.shields.io/github/last-commit/Jiiooo/tally?logo=github)

[📥 Download](https://jiiooo.github.io/tally-site/unduh.html) · [🎬 Demo](#-demo) · [📸 Screenshots](#-screenshots) · [🚀 Getting started](#-getting-started) · [🐞 Report a bug](https://github.com/Jiiooo/tally/issues/new)

<img src="docs/demo.gif" alt="Tally demo: the playable splash logo, the monthly summary, switching bank cards, accepting a recurring bill, transactions and trends" width="280">

</div>

## 📑 Table of contents

- [At a glance](#-at-a-glance)
- [Demo](#-demo)
- [Screenshots](#-screenshots)
- [Features](#-features)
- [How it works](#-how-it-works)
- [Privacy & security](#-privacy--security)
- [Tech stack](#-tech-stack)
- [Getting started](#-getting-started)
- [Project structure](#-project-structure)
- [Roadmap & known limitations](#-roadmap--known-limitations)
- [FAQ / troubleshooting](#-faq--troubleshooting)
- [Credits & license](#-credits--license)

Logging expenses by hand rarely lasts. Indonesian banks already email you about almost every transaction, so Tally reads those emails and keeps the log for you.

## 👀 At a glance

| | |
|---|---|
| 🏦 **Supported banks** | Livin' by Mandiri, wondr by BNI, BRImo, myBCA and BCA credit cards, blu by BCA Digital, Bank Jago, SeaBank |
| ✍️ **Manual entry only** | CIMB Niaga, OCBC, Permata, Jenius, Superbank, Danamon, UOB, BSI, BTN (their emails are not read yet) |
| 🤖 **Automatic** | Syncs when you open the app and, if you turn it on, about once an hour in the background |
| 📱 **On-device parsing** | Email content never leaves the phone; only the parsed result is stored |
| ✍️ **Quick entry** | One line of text, a receipt photo, or your voice |
| 🔔 **Reminders** | Recurring bills and budget limits |
| 🌐 **Interface** | English or Indonesian, switchable any time; dark, light or system theme |

<p align="right"><a href="#top">↑ back to top</a></p>

## 🎬 Demo

The GIF at the top is rendered from the app's real UI code with made-up data: the splash logo you can pluck like strings, the monthly summary, switching between bank cards, accepting a suggested bill, the transaction list, and the trends screen.

<p align="right"><a href="#top">↑ back to top</a></p>

## 📸 Screenshots

| Summary | Bills & budgets | Transactions | Trends |
|:---:|:---:|:---:|:---:|
| ![Monthly summary with bank cards and a daily chart](docs/screenshots/summary.png) | ![Recurring bills and budgets](docs/screenshots/bills-budgets.png) | ![Transactions grouped by day](docs/screenshots/transactions.png) | ![Six-month trends](docs/screenshots/trends.png) |

<details>
<summary><b>More screenshots: light theme, first-time guide</b></summary>

| Light theme | First-time guide |
|:---:|:---:|
| <img src="docs/screenshots/light.png" alt="Summary in the light theme" width="280"> | <img src="docs/screenshots/guide.png" alt="Guide page that explains the Google warning" width="280"> |

</details>

All names and amounts in the pictures are made up.

<p align="right"><a href="#top">↑ back to top</a></p>

## ✨ Features

<details open>
<summary><b>📬 Automatic logging</b></summary>

- 🏦 **Bank emails become transactions:** QRIS, transfers, BI-FAST, top-ups, card payments and refunds, with amount, fee, merchant and time.
- ⏰ **Background sync** about every hour through WorkManager, with a notification for new transactions. If the phone keeps stopping it, the app warns you and opens the right settings page.
- 🧾 **Nothing is lost quietly:** emails that cannot be parsed land in a "To review" queue.
- ♻️ **Safe to repeat:** syncing again never duplicates a transaction or overwrites your edits.
</details>

<details>
<summary><b>✍️ Quick entry</b></summary>

- ⌨️ **Text:** type `Coffee 20k gopay` (or `Kopi 20rb gopay`) and the amount, name and source are filled in.
- 📷 **Receipt photo:** read on the device with ML Kit, then you confirm the result.
- 🎙️ **Voice:** uses the phone's own on-device speech recognizer, in English or Indonesian to match the app.
- 👛 **E-wallets:** GoPay, OVO, DANA and ShopeePay as sources. A top-up and the spending it paid for in the same month are not counted twice.
</details>

<details>
<summary><b>📊 Insights</b></summary>

- 💳 **Swipeable bank cards** that filter the total, chart, categories and list.
- 🔁 **Recurring bills:** detected from at least three similar payments about a month apart, then you decide whether to be reminded two days ahead.
- 🎯 **Budgets** per category, with alerts at 80% and 100%.
- 📈 **Trends** over 6 or 12 months, compared fairly with the same day of earlier months.
</details>

<details>
<summary><b>🗂 Organising</b></summary>

- 🏷 **Your own categories** with icon and colour, and rules per merchant.
- 🧹 **Bulk tidy-up:** sort each uncategorised merchant once and all its transactions follow.
- 🔀 **Own transfers** between your accounts are left out of your spending.
</details>

<details>
<summary><b>📤 Your data</b></summary>

- 📄 **CSV export and import.** Import previews the result, skips what already exists, and can be undone.
- 🗑 **Delete your account** and everything in it from inside the app.
</details>

<p align="right"><a href="#top">↑ back to top</a></p>

## 🧭 How it works

### From email to expense

```mermaid
flowchart TD
    G[Gmail<br/>read-only] -->|search by bank sender| E[Email on the phone]
    E --> C{Authenticated and<br/>addressed to you?}
    C -->|No| X[Ignored]
    C -->|Yes| P{Bank parser}
    P -->|Parsed| T[Category rules and<br/>own-transfer check]
    P -->|Not recognised| R[Needs review queue<br/>sender, subject, time only]
    T -->|amount, merchant, time| S[(Supabase Postgres<br/>Row Level Security)]
    R --> S
    S --> U[Summary, bills,<br/>budgets, trends]
```

### Background sync

```mermaid
sequenceDiagram
    participant W as WorkManager (~1 h)
    participant L as Cross-isolate locks
    participant G as Gmail
    participant S as Supabase
    participant N as Notifications
    W->>L: app on screen? sync already running?
    L-->>W: free, continue
    W->>S: refresh the session if it is about to expire
    W->>G: fetch bank emails since the last checkpoint
    W->>S: insert new rows (duplicates ignored)
    W->>S: read budgets and bills
    W->>N: new transactions, budget limits, bills due soon
    Note over W,S: On failure the checkpoint stays, so the next run catches up
```

<p align="right"><a href="#top">↑ back to top</a></p>

## 🔒 Privacy & security

- 📱 **Email content stays on the phone.** The Gmail access token lives in memory only. The server receives the parsed result: amount, merchant, time and similar fields.
- 🛂 **Forged emails are rejected.** The sender must pass the DKIM/DMARC result that Gmail adds, and the signed `To` header must be your address, so someone else's real bank email cannot be replayed into your log.
- 🧱 **Isolation in the database,** not just in the app: Row Level Security on every table, column-level grants, length checks and row limits per user.
- 🔑 **No session clashes.** Supabase refresh tokens work once, so the app and the background worker refresh them under a shared lock.
- 🕵️ **No analytics or ads.** The ML Kit library may send technical usage data to Google, but never the receipt photo or its text. Details are in the [privacy policy](https://jiiooo.github.io/tally-site/privacy.html) (Indonesian, with an English summary).

> [!WARNING]
> Google has not verified this app, so granting Gmail access shows a "Google hasn't verified this app" screen. Continue only if you trust the build you installed, or build it yourself with your own keys.

<p align="right"><a href="#top">↑ back to top</a></p>

## 🧰 Tech stack

| Area | Technology |
|---|---|
| Framework | ![Flutter](https://img.shields.io/badge/Flutter-02569B?logo=flutter&logoColor=white) ![Dart](https://img.shields.io/badge/Dart-0175C2?logo=dart&logoColor=white) |
| State management | Provider |
| Backend | ![Supabase](https://img.shields.io/badge/Supabase-3ECF8E?logo=supabase&logoColor=white) ![PostgreSQL](https://img.shields.io/badge/PostgreSQL-4169E1?logo=postgresql&logoColor=white) (Auth, Row Level Security) |
| Email | ![Gmail](https://img.shields.io/badge/Gmail_API-EA4335?logo=gmail&logoColor=white) with the `gmail.readonly` scope |
| Sign-in | ![Google](https://img.shields.io/badge/Google_Sign--In-4285F4?logo=google&logoColor=white) |
| Background work | WorkManager |
| On-device input | ML Kit text recognition, Android speech recogniser |
| Native code | ![Kotlin](https://img.shields.io/badge/Kotlin-7F52FF?logo=kotlin&logoColor=white) plugins for notifications and the file picker, in [`packages/`](packages) |
| Tests | `flutter_test`: more than 1,100 unit, widget and layout tests that need no network |

The design system, "Midnight Cards", is described in [DESIGN.md](DESIGN.md) (Indonesian).

<p align="right"><a href="#top">↑ back to top</a></p>

## 🚀 Getting started

**Just want to use it?** Get the APK from the [download page](https://jiiooo.github.io/tally-site/unduh.html), which also explains the installation step by step in Indonesian.

**Want to build it?** You need the [Flutter SDK](https://docs.flutter.dev/get-started/install) (Dart 3.13 or newer) and an Android device or emulator.

```bash
git clone https://github.com/Jiiooo/tally.git
cd tally
flutter pub get
flutter analyze
flutter test
```

Those commands work without any keys. To run the app, bring your own Supabase and Google Cloud projects:

```bash
cp env.example.json env.json   # fill in the three values below
flutter run --dart-define-from-file=env.json
```

| Value | Where it comes from |
|---|---|
| `SUPABASE_URL` | Supabase project settings |
| `SUPABASE_ANON_KEY` | Supabase project settings (the public key) |
| `GOOGLE_WEB_CLIENT_ID` | Google Cloud, OAuth client of type *Web* |

> [!NOTE]
> The keys of the published app are not in this repository. `env.json`, `android/key.properties` and keystores are ignored by git.

<details>
<summary><b>Setting up Supabase, Google Cloud and release signing</b></summary>

1. Create a Supabase project and run the files in `supabase/migrations/` in order.
2. Enable the Gmail API, add the `gmail.readonly` scope, and create the Web and Android OAuth clients.
3. Turn on the Google provider in Supabase Auth.
4. For release builds, create a signing key with `tool/buat_kunci_rilis.sh`.

Every step is explained in [docs/SETUP.md](docs/SETUP.md).
</details>

<p align="right"><a href="#top">↑ back to top</a></p>

## 📁 Project structure

<details>
<summary>Show tree</summary>

```
lib/
├── auth/         # Google sign-in, registration, session guard, account deletion
├── gmail/        # Gmail client, MIME decoding, HTML to text
├── parsers/      # One pure parser per bank, plus sender verification
├── sync/         # Fetch, parse, store; category and own-transfer rules
├── background/   # Hourly run, cross-isolate locks, notifications
├── data/         # Bills, budgets, trends, CSV and database access
├── quick_entry/  # Text, receipt and speech parsing
├── core/         # Theme, motion, splash, navigation dock, update check
└── features/     # Screens
packages/
├── tally_notify/ # Kotlin plugin: notifications and phone settings pages
└── tally_files/  # Kotlin plugin: save and open files without storage permission
supabase/migrations/  # Schema, Row Level Security, limits
test/                 # Mirrors lib/, with anonymised email fixtures
docs/                 # Setup guide and README assets
```
</details>

<p align="right"><a href="#top">↑ back to top</a></p>

## 🚧 Roadmap & known limitations

- [x] Mandiri, BNI and blu parsers with sender verification
- [x] BRI, BCA, Jago and SeaBank parsers (BRI, BCA and Jago are based on masked public samples: [reports of misread emails](https://github.com/Jiiooo/tally/issues) are welcome)
- [x] Background sync, budgets, trends and recurring bills
- [x] CSV export and import, in-app account deletion
- [x] First-time guide and new-version notice
- [x] English and Indonesian interface
- [x] Nine more banks as sources for manual entries
- [ ] CIMB, OCBC, Permata and Jenius parsers (waiting for masked sample emails)
- [ ] 32-bit Android build (the APK is 64-bit only)
- [ ] Google verification: until then, at most 100 users can connect Gmail

<p align="right"><a href="#top">↑ back to top</a></p>

## ❓ FAQ / troubleshooting

<details>
<summary><b>Can Tally send, change or delete my email?</b></summary>

No. It asks for the read-only Gmail scope and searches only for the supported banks' sender addresses.
</details>

<details>
<summary><b>No transactions were found</b></summary>

Check that email notifications are switched on in your bank's app and that they go to the Gmail account you signed in with. The first sync reads the last 90 days.
</details>

<details>
<summary><b>Background sync stops after a while</b></summary>

Some phones close background apps. Tally shows a warning after 24 hours without a successful sync, with a button to the auto-start settings.
</details>

<details>
<summary><b>Why can't I delete a transaction that came from an email?</b></summary>

Only entries you typed or imported can be deleted, so the log stays in step with your bank. A transfer to your own account can be marked as such, which takes it out of your spending.
</details>

<details>
<summary><b>Does it work with other banks?</b></summary>

Not yet, but you can still add those expenses by hand. To add a parser, implement `BankParser` in `lib/parsers/` and include an anonymised sample email in `test/fixtures/`.
</details>

<details>
<summary><b>Sign-in fails on my own build</b></summary>

Register the SHA-1 of the key that signed your build as an Android OAuth client. See [docs/SETUP.md](docs/SETUP.md).
</details>

<p align="right"><a href="#top">↑ back to top</a></p>

## 📄 Credits & license

Built by [Jiiooo](https://github.com/Jiiooo). Released under the [MIT](LICENSE) license © Jiiooo.

- Fonts: [Bricolage Grotesque](assets/fonts/OFL-BricolageGrotesque.txt) and [Plus Jakarta Sans](assets/fonts/OFL-PlusJakartaSans.txt), SIL Open Font License.
- The Google "G" on the sign-in button belongs to Google.
- Tally is not affiliated with any bank. Bank names are used only to say which emails it understands.
