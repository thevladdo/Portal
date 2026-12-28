<p align="center">
  <img src="docs/images/banner.svg" width="100%" alt="Portal. Your average speed, live as you drive. Made for Italy’s average-speed cameras, on iPhone and CarPlay.">
</p>

<h1 align="center">Portal: live average speed for iPhone and CarPlay</h1>

<p align="center">
  See your average speed between Italy’s average-speed cameras while you drive, on iPhone and CarPlay.
</p>

<p align="center">
  <img src="docs/images/hero.png" alt="Portal on iPhone: trip history, the average speed in a Tutor section, and a trip summary">
</p>

Tutor, SICVe and Vergilius, the average-speed systems on Italian motorways, time you between two gantries and divide the distance by the time. A speedometer doesn’t show that number. Portal does.

It works it out with GPS, in one of two ways. In **Automatic Tutor** it knows where the sections are, so it starts at the entry gantry and closes at the exit by itself. In **Manual** you press **Reset** as you pass under a gantry. The average shows up on the Lock Screen and on the CarPlay display too, as a Live Activity, and if it stays above 130 km/h you hear a sound.

What else is in there:

- 234 sections it can recognise: Tutor and SICVe motorways, Vergilius on the A2, and others mapped in OpenStreetMap
- a calibration that makes Portal read like your dashboard
- an estimate for tunnels, until GPS comes back
- a history of your drives, section by section
- a light and a dark theme, each with its own icon
- eleven languages

> [!IMPORTANT]
> Portal helps you drive, it doesn’t measure anything officially. What counts is the speed limit and what the enforcement system reads. Set it up before you leave and keep your eyes on the road: while you drive, it works hands-free through the Live Activity, CarPlay and Siri.

## Contents

- [Getting started](#getting-started)
- [User guide](#user-guide)
- [Languages](#languages)
- [In italiano](#in-italiano)
- [Data sources](#data-sources)
- [Development](#development)
- [Legal notes](#legal-notes)
- [License](#license)

## Getting started

You need a Mac with **Xcode 27.2** or later, an Apple account, and an iPhone with **iOS 27** or later. The iOS Simulator will do if you only want a look. A free Apple account is enough for your own iPhone, with [one catch](#free-apple-accounts).

### Run it in the Simulator

```bash
git clone https://github.com/thevladdo/Portal.git
cd Portal
open Portal.xcodeproj
```

Choose the **Portal** scheme and an iPhone simulator, then press **Run** (⌘R).

The Simulator has no GPS of its own, so you have to lend it a drive. Use **Features › Location › Freeway Drive**, or this command:

```bash
xcrun simctl location booted start --speed=33 45.40,9.30 45.90,9.30
```

In debug builds, **Settings › Try a Simulated Section** plays a section of the A1 with no location at all.

### Run it on your iPhone

1. Your Apple team goes in a small file that git ignores, so it never ends up in the repository. Copy the example:

   ```bash
   cp Config/Local.xcconfig.example Config/Local.xcconfig
   ```

   Then put your own values in it:

   ```
   DEVELOPMENT_TEAM = ABCDE12345
   PORTAL_BUNDLE_ID = com.yourname.portal
   ```

   The Team ID is in Xcode › Settings › Accounts once you select the team, or under Membership on developer.apple.com. The bundle identifier has to be one nobody else has registered, so use your own domain or name.

2. Connect the iPhone, select it in Xcode and press **Run**.
3. The first time, iOS wants two things from you: **Developer Mode** turned on (Settings › Privacy & Security › Developer Mode) and your developer profile trusted (Settings › General › VPN & Device Management).

> [!TIP]
> Don’t pick the team in Xcode’s **Signing & Capabilities** tab. Xcode would write it into the project file, which git does track.

### Free Apple accounts

The catch is that the app stops opening after **7 days**, and iOS tells you it is no longer available. The 7 days start when Xcode creates the provisioning profile. Building again before they run out reuses the same profile, so it buys you no time. Wait for it to expire, connect the iPhone and press **Run**: you get a new profile and another 7 days. History and settings survive, as long as you don’t delete the app. With a paid Apple Developer Program membership this limit goes away.

## User guide

### First launch

<p align="center"><img src="docs/images/first-launch.png" alt="Portal’s welcome screen and the choice between light and dark theme"></p>

Portal asks for your name, which it only uses to greet you and which never leaves the iPhone. Then you choose a theme and decide on three permissions. You can skip any step.

| Permission                      | What it’s for                                                                                                                  |
| ------------------------------- | ------------------------------------------------------------------------------------------------------------------------------ |
| **Location: Precise**           | Distance and average speed come from GPS. With an approximate location there is nothing to measure.                            |
| **Location: Always** (optional) | Starting with CarPlay while the screen is locked, and picking a measurement back up if iOS closes the app while you drive.     |
| **Notifications** (optional)    | The sound above 130 km/h.                                                                                                      |

To change your mind, go to **Settings › iPhone Permissions**. It also shows whether **Live Activities** are on, and without them there is no widget on CarPlay. **Settings › Replay Introduction** runs the introduction again.

### Measuring

<p align="center"><img src="docs/images/measure.png" alt="The Drive screen ready to start, and measuring the average speed in a Tutor section on the A1"></p>

Pick a mode at the top of the Drive screen and tap **Start Measuring**. Portal remembers the mode for next time.

- **Automatic Tutor** measures the whole drive and spots the sections it knows. Everywhere else you still have the GPS average and Reset.
- **Manual** leaves the gantries to you. Press **Reset** as you pass under one: from there on, the average since Reset is the section average, and the 130 km/h alert follows it.

The big number in the ring changes with where you are. It can be the average of the section, the average since Reset, or the average of the whole drive. Current speed, distance and time sit below it. Inside a section Portal recognises, the dots of the ring light up one by one from the entry gantry to the exit.

You can also go by the colour of the light behind the ring:

| Light        | Meaning                                                      |
| ------------ | ------------------------------------------------------------ |
| **Grey**     | Ready, not measuring.                                        |
| **Blue**     | Measuring, with the average under 130 km/h.                  |
| **Red**      | The average is over 130 km/h. A line at the top says so too. |
| **Very dim** | No GPS, as in a tunnel. The average is an estimate.          |

**End** stops the measurement and opens its summary.

### Reset inside a section

<p align="center"><img src="docs/images/reset.png" alt="A section average over 130, and the same section after a Reset"></p>

If you press **Reset** inside a section Portal has recognised, the section goes on. The big number starts again from there, and the average of the whole section stays underneath as **total**. Two taps close together count as one.

### Alerts, Live Activity and CarPlay

<p align="center"><img src="docs/images/live-activity.png" width="62.5%" alt="Live Activity with the average speed on the iPhone Lock Screen"></p>

The **Section sound alert** goes off when the section average has been above 130 km/h for 5 minutes, or for as long as you choose in Settings. It sounds once per stretch, and on CarPlay as well. The **Gantry warning at 1 km** belongs to Automatic mode. It tells you that a recognised section is about to start or end, and ignores the ones in the opposite direction.

The **Live Activity** puts the average and the section on the Lock Screen, in the Dynamic Island and on CarPlay, over the same coloured light. At a gantry it says _Section entry_ for 30 seconds, or _Section exit_ for 60, so you have time to read the final average.

In a **tunnel** GPS drops out. Portal carries on at the last speed it saw and marks the average as an _estimate_. When the signal returns, it works out which gantries you passed underground and replaces the estimate with the real average, computed on the section’s route.

### Starting with CarPlay

A Shortcuts automation can start Portal when the iPhone connects to the car. You’ll find the same steps in **Settings › CarPlay Start**.

1. In **Shortcuts › Automation**, create **CarPlay › Connects** and set it to **Run Immediately**.
2. Add **Start Portal with CarPlay**, then **Open App › Portal**.
3. If you want it to stop by itself too, create **CarPlay › Disconnects** with **Disconnect Portal from CarPlay**. Portal waits 30 seconds before ending a measurement that CarPlay started. Reconnect in time and the same one goes on.

The average starts the first time you go above 10 km/h, so the minutes spent parked with the engine on don’t count. Until then the Live Activity says so.

Location has to be set to **Always**, and Live Activities have to be on.

### Marking gantries

The official census lists some sections without coordinates, so Portal knows they exist but not where. You can teach it. Tap the pin on the Drive screen as you pass under the entry gantry, and again under the exit one, or tell Siri _“Mark a gantry with Portal”_ both times. From then on Portal recognises that section. It stays on your iPhone, catalogue updates don’t touch it, and you’ll find it in **Sections and Coverage**.

### History and summaries

<p align="center"><img src="docs/images/history.png" alt="History grouped by day and a trip summary"></p>

The clock button opens **History**. Your last drive is at the top and the others follow by day, each with its time, distance, duration, number of sections and average.

Tap a drive for its **summary**: both averages (dashboard and GPS), distance, time, every section, and every interval between one Reset and the next. Tap a row to see its details.

To delete a drive, swipe left on it. Swiping all the way deletes it at once, without asking. **Edit** lets you delete several together, and that one does ask.

Drives are saved in a file on the iPhone. If you’d rather keep none, turn saving off in Settings.

### Speedometer calibration

<p align="center"><img src="docs/images/calibration.png" alt="Speedometer calibration, and the vehicle with its tyres"></p>

Car speedometers read a little high, and by law never below the true speed. That is why Portal and your dashboard disagree. To make them agree:

1. Open **Settings › Speedometer Calibration** while someone else drives, or with the car on cruise control.
2. Type the speed on the dashboard and tap **Capture Point**. Portal pairs it with the GPS average of the last 5 seconds, in whole km/h like the dashboard.
3. Do it again at a few different speeds, up to 10 points.

Portal fits a percentage plus a fixed margin through your points, the way manufacturers do, and the estimate holds from 10 to 180 km/h. The margin stays between 0 and 4 km/h, as in UN Regulation 39, so a few points at similar speeds can’t tilt the line. If a reading is far from the GPS, Portal asks before saving it. Turn on **Show dashboard values** and the Drive screen, the Live Activity and the history all switch to dashboard speeds. The 130 km/h alert doesn’t: it stays on the true GPS average, because that is what the enforcement system measures.

Each vehicle in **Vehicles and Tyres** has its own calibration. Give it a tyre size such as 205/55 R16 and it works out diameter and circumference.

The size also matters for the calibration. A speedometer counts wheel turns, so taller tyres make it read lower at the same true speed. Every point remembers the tyres it was captured with: when you fit another size, Portal rescales the old points and you don’t have to start over. If you had only mistyped the size, say so when Portal asks and the calibration stays as it was. Tread wear and new tyres of the same size aren’t visible to Portal: after changing those, capture the points again.

### Sections and coverage

<p align="center"><img src="docs/images/coverage.png" width="62.5%" alt="How many Tutor, SICVe and Vergilius sections Portal recognises"></p>

**Settings › Sections and Coverage** compares, for Tutor, SICVe, Vergilius and the other average-speed systems, how many sections the official census lists and how many Portal can recognise. Some are _still to confirm_: Portal works out where their gantries are from the kilometres in the census, and can be off by a few hundred metres. Portal confirms each one the first time you drive it cleanly from entry to exit.

The catalogue looks for updates once a day when you open the app, or when you tap **Check for Updates**. A new version replaces yours only if it is complete and valid. If one arrives while you are in a section, that section still ends with the gantries it started with.

### Appearance

<p align="center"><img src="docs/images/appearance.png" alt="A section being measured and Settings, in the light theme"></p>

**Settings › Appearance** offers **Light**, **Dark** and **Automatic**, which follows the iPhone. The Home Screen icon changes too, and iOS announces it with a short message every time. In Automatic, the icon follows the style you chose for the Home Screen (touch and hold it, then **Edit › Customise**).

### Privacy

Portal has no account, no server and no analytics. Locations, history, vehicles and marked sections stay on the iPhone. It goes online only to download the public section catalogue.

## Languages

Italian, English, French, Spanish, Romanian, German, Dutch, Hungarian, Turkish, Japanese and Simplified Chinese.

Portal follows the iPhone, and falls back to English if it doesn’t speak its language. To use another one for Portal only, open **Settings › Language**. It takes you to Portal’s page in the iOS Settings app, where **Preferred Language** applies to the app, the widget and the Live Activity.

The strings live in the String Catalogs under `Portal/Resources`: `Localizable`, `InfoPlist` for the permission prompts and `AppShortcuts` for the Siri phrases.

## In italiano

Portal è un’app per iPhone e CarPlay che ti mostra la velocità media mentre guidi nelle tratte controllate da Tutor, SICVe e Vergilius. Calcola la media con il GPS e la tiene sulla schermata di blocco e sul display dell’auto, con un avviso sonoro se resti sopra i 130 km/h. Riconosce 234 tratte sulle autostrade e sulle strade italiane, continua con una stima in galleria e conserva lo storico dei viaggi sul tuo iPhone. L’app è tutta in italiano, questa pagina è in inglese.

## Data sources

- **OpenStreetMap**: the motorways, the milestones, the mapped cameras and gantries, and the `enforcement=average_speed` sections. © OpenStreetMap contributors, available under the [Open Database License](https://www.openstreetmap.org/copyright).
- **Italian Ministry of Infrastructure and Transport**: the census of speed-enforcement devices ([velox.mit.gov.it](https://velox.mit.gov.it)) says which sections exist and at which kilometres they start and end.
- **Italian Ministry of Enterprises and Made in Italy**: the [register of fuel stations](https://www.mimit.gov.it/it/open-data/elenco-dataset/carburanti-prezzi-praticati-e-anagrafica-degli-impianti), under the [IODL 2.0](https://www.dati.gov.it/content/italian-open-data-license-v20), gives known kilometres on roads where OpenStreetMap has no milestones.

`Tools/routes.py` puts them together into [`Data/Routes.geojson`](Data/Routes.geojson), an open database you can use too: see [THIRD-PARTY.md](THIRD-PARTY.md).

## Development

### Project layout

| Folder               | Contents                                                              |
| -------------------- | --------------------------------------------------------------------- |
| `Portal/App`         | App entry, root navigation, greetings and calendar                    |
| `Portal/Measurement` | Trip maths, GPS session, history file                                 |
| `Portal/Catalog`     | Section catalogue, gate detection, catalogue updates, marked sections |
| `Portal/Alerts`      | Live Activity and notifications                                       |
| `Portal/DesignSystem` | Colours, the light, the dotted ring and buttons                       |
| `Portal/Features`    | Drive, onboarding and settings screens                                |
| `Portal/Vehicle`     | Vehicles, tyres and speedometer calibration                           |
| `Portal/Intents`     | Shortcuts and Siri actions                                            |
| `PortalActivity`     | Live Activity widget extension                                        |
| `Tests`              | Deterministic checks run without a simulator                          |
| `PortalUITests`      | Interface tests and README screenshots                                |
| `Tools`              | Catalogue, localisation, icon and image scripts                       |
| `Data`               | Section catalogue built from open data, downloaded by the app         |
| `Config`             | Signing settings (`Local.xcconfig` is yours and ignored)              |

### Checks

```bash
Tests/run-checks.sh
```

Covers trip maths, calibration, tunnels, history storage and every way a catalogue update can go. It compiles with `swiftc` and runs on the Mac in a few seconds, no simulator needed. With `--live` it builds the catalogue from the real sources; with `--live --write-bundle` it also refreshes the copy shipped in the app.

```bash
xcodebuild test -project Portal.xcodeproj -scheme Portal -destination 'platform=iOS Simulator,name=iPhone 17'
```

Runs the interface tests: onboarding, the theme and its icon, both measurement modes, relaunches, history, vehicles and calibration. One test goes through the app in English and fails on any text left in Italian, another checks the language Portal picks for the iPhone.

```bash
python3 -I Tools/check-localizations.py
```

Fails if a string the compiler extracts is missing from the String Catalogs, or isn’t translated into all eleven languages.

### Icons and images

```bash
swift Tools/icon.swift
```

Draws the light, dark and tinted app icons into the asset catalogue. The images on this page are screenshots taken by `testScreenshots` and framed with [Shots](https://shots.so). `Tools/images.swift` rounds their corners, and the top of the file explains how to make them. `docs/images/banner.svg` is the animated header, with its text already turned into outlines, and `docs/images/social-preview.jpg` is the picture GitHub shows when you share the link.

### Section catalogue

```bash
python3 -I Tools/routes.py
Tests/run-checks.sh --live --write-bundle
```

The first command rebuilds `Data/Routes.geojson` from the [data sources](#data-sources). It takes a while, because the public OpenStreetMap servers are slow and often busy. The second one adds today’s census and refreshes the copy shipped in the app. Installed apps download `Data/Routes.geojson` from the main branch of this repository.

## Legal notes

- Portal is an independent project. It isn’t affiliated with, endorsed by or connected to Autostrade per l’Italia, Movyon, Anas, the Italian ministries, the police or Apple. Tutor, SICVe, Vergilius, iPhone, CarPlay and the other names belong to their owners, and appear here only to say what Portal works with.
- Portal doesn’t detect, jam or communicate with any enforcement device, and it can’t tell whether one is switched on. It only compares your position with places that are already public, or that you marked yourself.
- The average it shows is an estimate from GPS. It has no legal value and is no defence against a fine. Drive within the limits: you are responsible for how you drive.

Spotted something here that belongs to you? [Open an issue](https://github.com/thevladdo/Portal/issues) and it will be looked at.

## License

Portal is source available. You can read the code, build it, install it on your own devices and change it for personal, noncommercial use. You can’t distribute it, sell it or publish it on the App Store, TestFlight or any other store, not even for free or under another name.

- [LICENSE](LICENSE): the PolyForm Strict License 1.0.0
- [ADDITIONAL-PERMISSIONS.md](ADDITIONAL-PERMISSIONS.md): what you may do beyond it, such as changing Portal for yourself or forking it to propose a change
- [THIRD-PARTY.md](THIRD-PARTY.md): data and images that belong to others and keep their own terms, such as OpenStreetMap
- [CONTRIBUTING.md](CONTRIBUTING.md): what you agree to when you open a pull request

This is a summary. The files above are what counts.
