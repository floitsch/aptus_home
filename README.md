# Aptus Door

A Flutter app to open doors via the Aptus portal.

## Prerequisites

- Flutter SDK (tested with 3.41.2)
- Android phone with USB debugging enabled
- ADB (`sudo pacman -S android-tools` on Arch)

## Setup

### Flutter SDK

Using a local Flutter install (e.g. in `~/NOSAVE/playground/flutter/flutter/bin`):

```bash
export PATH="$HOME/NOSAVE/playground/flutter/flutter/bin:$PATH"
```

The system-installed Flutter (`/usr/bin/flutter` from the Arch package) has a
read-only Kotlin sessions directory issue. Use a user-local install instead.

### Phone

1. Enable Developer Options: Settings > About phone > tap "Build number" 7 times
2. Enable USB debugging: Settings > Developer options > USB debugging
3. Plug in via USB, start ADB, accept the prompt on the phone:

```bash
adb start-server
adb devices   # should show your device
```

## Running

```bash
cd aptus_door
flutter pub get
flutter run
```

## Usage

1. Enter the portal URL (e.g. `https://cerespanorama.aptustotal.se`), username, and password
2. Credentials are saved for next launch
3. Tap "Unlock door" on any door card
4. The apartment door uses the login password as unlock code automatically
