# SpendTrack – UPI + cash expense tracker for iPhone

SwiftUI + SwiftData app, iOS 17 or later, no third-party libraries. Your data stays on your phone.

## What it does
- **Auto UPI capture**: when your bank's debit SMS arrives, a Shortcuts automation hands it to SpendTrack. The app opens (or sends a notification) and asks **what the payment was for** (category) and **who you paid** (pre-filled from the SMS where possible).
- **Remembers payees**: the next time you pay the same UPI ID or person, the name and category are suggested.
- **Broad + detailed categories**: pick a broad category (Food, Entertainment, Shopping, Transport, Bills & Recharge, Health, Education, Travel, Personal, Other) and, optionally, a sub-category (Restaurants, Groceries, Movies, Subscriptions, Cab & Auto…). Insights can show either level. You can add or delete categories at both levels in Settings.
- **Manual payments**: cash, card or UPI, with a back-dated time if you need one.
- **Multiple UPI IDs per account**: add all your IDs (GPay/PhonePe/Paytm…) under one bank account. They're used to work out which account paid, and your own ID is never mistaken for the payee.
- **Trip mode**: start a trip, and every payment (UPI or cash) goes into it until you end it. You can give a trip a budget and see a category breakdown and per-day spend. If you back-date a cash payment, it lands in whichever trip covered that day.
- **Totals and insights**: today/week/month totals on Home; history by week/month/year with search and filters; charts by category, by day, top payees and UPI vs cash. A toggle lets you leave trip spending out.
- **Duplicates handled**: the same UPI ref number, or the same amount within 3 minutes, is logged only once.
- **CSV export**.

## Install on your iPhone from Windows (no Mac needed)
GitHub's Mac machines build the app, and **Sideloadly** on Windows installs it with your normal Apple ID.

### 1. Build the app on GitHub (free)
1. Create a free account at github.com → **New repository** → name it `SpendTrack`. Public is easiest (unlimited free Mac build minutes); private works too.
2. In the new repo, click **uploading an existing file**. Drag in the `SpendTrack` folder, the `SpendTrack.xcodeproj` folder and `README.md` from this zip → **Commit changes**.
3. Add the build script: **Add file → Create new file**, name it `.github/workflows/build-ipa.yml`, paste in the contents of that file from this zip → **Commit changes**. (Windows Explorer hides/skips folders starting with a dot, which is why this is done by hand.)
4. Go to the **Actions** tab. The build starts automatically and takes about 5–10 minutes. Green tick = done.
5. Open the finished run → under **Artifacts** download **SpendTrack-ipa** → unzip it to get `SpendTrack.ipa`.

   If the run fails (red cross), download the **build-log** artifact and send the `error:` lines to Claude to fix.

### 2. Install it with Sideloadly
1. On Windows, install **iTunes** and **iCloud** from Apple's website, not the Microsoft Store versions. Sideloadly can't talk to the phone without them.
2. Install **Sideloadly** from sideloadly.io.
3. Plug in the iPhone with a cable, unlock it and tap **Trust This Computer**.
4. Open Sideloadly, drag in `SpendTrack.ipa`, type your Apple ID and click **Start**. You can use a spare Apple ID if you prefer.
5. On the iPhone:
   - **Settings → General → VPN & Device Management** → tap your Apple ID → **Trust**.
   - **Settings → Privacy & Security → Developer Mode** → turn it on. The phone restarts.
6. Open SpendTrack and allow notifications.

**Limits of a free Apple ID:** the app stops opening after 7 days until you re-sign it (plug in and click Start again in Sideloadly, or turn on its auto-refresh option). Your data stays on the phone through re-installs. Free accounts can also only have 3 sideloaded apps at a time. A paid Apple Developer account ($99/year) extends signing to a year.

## Turn on automatic UPI capture (one-time)
iOS doesn't let any app read your SMS or other apps' notifications. The supported workaround is a Shortcuts **Message** automation:

1. **Shortcuts** app → **Automation** → **+** → **Message**.
2. **Message Contains** → type the word your bank uses, usually `debited` (HDFC UPI uses `Sent Rs`). Leave Sender empty.
3. Choose **Run Immediately** and switch off **Notify When Run** → **Next**.
4. **New Blank Automation** → **Add Action** → search *SpendTrack* → **Log UPI Payment**.
5. Tap **Message text** → choose the **Shortcut Input** variable → **Done**.
6. Repeat for each wording your banks use.

**Log UPI Payment** opens the app straight onto the category screen. If you'd rather stay in GPay/PhonePe, or the phone was locked, use **Log UPI Payment (Notify)** instead: it saves the payment quietly and sends a notification you tap to categorise. Anything you skip waits under **Home → Needs a category**.

To check how SpendTrack reads your bank's SMS format, use **Settings → Test with a bank SMS**.

## Files
| File | What's in it |
|---|---|
| `Models.swift` | Expense, Trip, SpendCategory, BankAccount (many UPI IDs), PayeeRule |
| `SMSParser.swift` | Reads amount, payee, payee UPI ID, account digits and UPI ref from bank SMS |
| `ExpenseStore.swift` | Database setup, duplicate check, trip assignment, notifications |
| `Intents.swift` | The Shortcuts actions |
| `*View.swift`, `CategorizeSheet.swift`, `ExpenseEditor.swift` | The screens |
