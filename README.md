# 1 Million Steps

A mobile game where real walking moves you through virtual marathons across Turkey. Every week new races open, from a 10K on Istanbul's cobblestones to an ultra through Cappadocia's valleys. Join one, walk in real life, and watch yourself move along the course. Finish to earn a medal and coins, then spend the coins on shoes and tracksuit sets that make you faster in the right weather and on the right terrain.

Built with Flutter. Targets Android and iOS, with Turkish UI. Windows desktop is used for quick testing.

## How it works

- **Training first.** New players start with a ladder of six training walks: a 2 km park walk, then 3, 5, 8, 15 and 30 km walks on different weather and terrain. They have no time limit, pay 15 coins per km and must be done in order. Finishing stage 4 unlocks short races, stage 5 half marathons and marathons, stage 6 ultras. Leaving a walk drops its progress, but you can start it again.
- **Weekly races.** Every Monday three races open: one short (10–15 km), one medium (half marathon to marathon) and one ultra (50–60 km). They close the next Monday at midnight. Races keep opening every week, but stay locked until the matching training stage is done. Names come from Turkish geography (Boğaz Maratonu, Peri Bacaları Ultra, Surlar 10K), never from real events.
- **One race at a time.** Training walks and races share one slot. Steps taken after you join count toward it. One step is 0.75 m before bonuses. Withdrawing loses your progress for that race.
- **Medals.** Finish fast for gold, a bit slower for silver, or before the race closes for bronze. Medal targets are set by distance (gold expects about 15,000 steps a day, silver about 10,000).
- **Coins.** 20 coins per km for gold, 75% of that for silver, 50% for bronze. New players start with 400.
- **Gear.** Shoes and tracksuit sets give percentage bonuses for weather (sunny, hot, rainy, windy, cold) or terrain (asphalt, trail, cobblestone, sand, mountain), and some give a bonus on every course. Bonuses from the two slots add up.
- **Fair steps.** Steps count from the first launch, steps typed in by hand do not count, and at most 50,000 count per day.

## Status

Early development. Single player. On iOS, steps come from Apple Health. Health gets the iPhone's steps minutes late, so while the app is open the iPhone's pedometer counts today's steps live (it asks for Motion & Fitness access). Android and Windows still use the debug buttons until Health Connect is wired up.

**Next**
- Real steps from Health Connect (Android)
- Multiplayer: leaderboards per race
- More gear slots, streaks, reminders

## Run

Requires the [Flutter SDK](https://docs.flutter.dev/get-started/install).

```
flutter pub get
flutter run -d windows     # or pick an Android emulator / device
flutter test
```

With fake steps, the race tab has two buttons in debug builds: **+5.000 adım (debug)** simulates walking and **Ertesi gün (debug)** moves the game clock one day ahead. Use the second one to get past the 50,000-steps-a-day cap or to test multi-day races (medal tiers, the weekly close). Debug steps and the day offset are saved, so a race can be tested across restarts.

Fake steps are used on Android and Windows. iOS reads real steps from Apple Health and has no test buttons. Its game is saved apart from the fake-steps game, so test progress never mixes with real progress.

Release builds hide the buttons. To keep them in a release build, build with `--dart-define=TEST_TOOLS=true`. To use fake steps on iOS, add `--dart-define=FAKE_STEPS=true`:

```
flutter build ipa --release --dart-define=FAKE_STEPS=true --dart-define=TEST_TOOLS=true
```

The flags live in `lib/build_flags.dart`. Leave them off for store builds.

### iOS

iOS builds need a Mac, so they run on GitHub Actions. The `iOS` workflow (`.github/workflows/ios.yml`) builds the app with the test buttons on, signs it and uploads it to TestFlight. Start it from the Actions tab or with:

```
gh workflow run ios.yml
```

It needs these repo secrets: `APP_STORE_CONNECT_ISSUER_ID`, `APP_STORE_CONNECT_KEY_IDENTIFIER`, `APP_STORE_CONNECT_PRIVATE_KEY` (the `.p8` App Store Connect API key) and `CERTIFICATE_PRIVATE_KEY` (the RSA key the distribution certificate is made from).

The build reads steps from Apple Health, so the workflow turns on the HealthKit capability for the bundle ID and makes fresh profiles when needed (`.github/scripts/prepare_signing.py`). For a build with fake steps and the test buttons, add `-f fake_steps=true`.

To install without TestFlight, make an Ad Hoc build instead. It runs only on the iPhones registered in the developer account:

```
gh workflow run ios.yml -f distribution=adhoc
```

It registers the iPhones in the `ADHOC_DEVICE_UDIDS` secret (space-separated UDIDs) and publishes an install page on GitHub Pages at `https://porphryion.github.io/OneMillionSteps/<ADHOC_PAGE_TOKEN>/`. Open it in Safari on the iPhone and tap Yükle. The token is a secret, so the page is unlisted. Adding an iPhone means adding its UDID to the secret and running the build again.

An uploaded build only reaches a phone once it is in a TestFlight group with testers. The `TestFlight testers` workflow (`.github/workflows/testflight-testers.yml`) prints the builds, groups and testers. It also makes sure an internal group has the latest build, adds the account holder as a tester and sends the invitation again if it was never accepted:

```
gh workflow run testflight-testers.yml
```

Set the optional `TESTER_EMAIL` secret to invite another App Store Connect user instead of the account holder.

For a public TestFlight link that needs no invitation email, run it with `public_link`. It fills in the test information, adds the latest build to the external `Public` group, submits it for beta app review and turns on the link. Run it again once Apple approves the build if the link could not be turned on yet. It needs the `REVIEW_CONTACT_PHONE` secret (the contact phone for beta app review, with the country code). The log masks the link, so copy it from App Store Connect:

```
gh workflow run testflight-testers.yml -f fix=false -f public_link=true
```

## Project layout

```
design-system/
  MASTER.md   design system: colors, type, spacing, components, Turkish copy rules
lib/
  game/       rules and state: balance (config.dart), courses and gear (catalog.dart),
              weekly schedule, formulas, controller, save
  steps/      step sources: Apple Health on iOS (native side in
              ios/Runner/AppDelegate.swift), fake steps elsewhere
  ui/
    theme/    design tokens and ThemeData
    widgets/  shared components (clay cards and buttons, mascot, course banner,
              race track, training ladder, medals, coins, chips)
    screens/  the four tabs and the marathon and training detail screens
assets/fonts/ Baloo 2 and Nunito (SIL OFL)
test/         unit and widget tests
```

All balance numbers live in `lib/game/config.dart`. Races and gear live in `lib/game/catalog.dart`. Every new screen or UI component follows `design-system/MASTER.md`.
