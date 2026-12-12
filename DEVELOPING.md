# Developing Pet Tracker

Technical notes for people building or changing the app. The friendly overview for families and testers
is in the [README](README.md).

Pet Tracker is the Flutter version (Android + iPhone) of
[Family Pet Tracker](https://github.com/OgJAkFy8/FamilyPetTracker). It uses the same Firebase household,
so phones running either app see the same pets, meals, health notes and reminders.

## Install

- **Android:** open the newest [release](../../releases) on the phone and install `PetTracker-N.apk`.
  It installs next to the older Android app (it has its own app ID, `com.knarrstudio.pettracker`).
- **iPhone:** needs an Apple Developer account; builds are then sent to TestFlight.

## What it does

- Dashboard: each pet's tile turns a different shade if it ate in the last few hours (set in Settings).
- Quick buttons on each pet: Feed, Pee, Poop, Vomit (and Walk for dogs) for indoor pets; Feed, Arrived,
  Left for outdoor cats; everything else under More.
- Basic mode (default): Feed is one tap (Dry, Wet, Wet + Dry, Top off). Advanced mode (Settings): Feed
  opens the full form with foods, portions, meds and how much of the last meal was eaten.
- Outdoor pets are logged as arrived a few minutes before a feeding, unless already marked as arrived.
- Pet page: feed, health and meds with counts, arrivals and departures for outdoor pets, history (entries
  can be edited), favorite foods and a suggested eating plan.
- Barcode scanning fills in food details.
- Feeding stations shared by several animals, with raccoon, possum and neighbor-cat visitors, and
  "picked up the bowls" to clear a station.
- Calendar with colored dots (red missed, blue today, orange tomorrow), Done/Undo, and phone reminders
  that ring only for the people assigned (none, one or several).
- Settings: pets, stations, family (head of household only), sharing with an invite code.
- Kids can join with just the invite code, without a Google account.

## Code layout

- `lib/data/`: models, Firestore access (`repo.dart`), food barcode lookup, insights and reminder logic
- `lib/ui/`: screens and widgets
- `lib/state.dart`: Riverpod providers; `lib/notifications.dart`: phone reminders
- `test/`: Flutter tests; `firestore-tests/`: security rules tests (`npm test` in that folder, uses the
  Firebase emulator)

## Build

GitHub Actions builds every push: it runs `flutter analyze` and `flutter test`, builds the APK, and
on `main` publishes it as a Release (`build-N`). A second job checks that the iPhone app compiles, and a
third runs the Firestore security rules tests.

Firebase settings are in `lib/firebase_options.dart`. Security rules are in `firestore.rules`.
