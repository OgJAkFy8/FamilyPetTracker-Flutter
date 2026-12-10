# Pet Tracker (Android + iPhone)

The Flutter version of [Family Pet Tracker](https://github.com/OgJAkFy8/FamilyPetTracker). It uses the same
Firebase household, so phones running either app see the same pets, meals, health notes and reminders.

## Install

- **Android:** open the newest [release](../../releases) on the phone and install `PetTracker-N.apk`.
  It installs next to the older Android app (it has its own app ID, `com.knarrstudio.pettracker`).
- **iPhone:** needs an Apple Developer account; builds are then sent to TestFlight.

## What it does

- Dashboard: each pet's tile turns a different shade if it ate in the last few hours (set in Settings).
- Pet page: feed (dry and wet, last meal and this meal, meds in food), health and meds with counts,
  arrivals and departures for outdoor pets, history, favorite foods and a suggested eating plan.
- Feeding stations shared by several animals, with raccoon, possum and neighbor-cat visitors.
- Calendar with colored dots (red missed, blue today, orange tomorrow), Done/Undo, and phone reminders
  that ring only for the people assigned (none, one or several).
- Settings: pets, stations, family (head of household only), sharing with an invite code.
- Kids can join with just the invite code, without a Google account.

## Build

GitHub Actions builds every push: it runs `flutter analyze` and `flutter test`, builds the APK, and
on `main` publishes it as a Release. A second job checks that the iPhone app compiles.

Firebase settings are in `lib/firebase_options.dart`. Security rules live in the Android repo
(`firestore.rules`).
