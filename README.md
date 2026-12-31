# ChesSir

Chess × conquest for Android. The main menu presents 17 chessboard battlefields
with different styles and rules. Army formations are designed by default;
random-army experiments are kept in test tools, not offered as player scenarios.
The surrounding strategic layer is still being designed; the
province/recruitment/economy screen is explicitly experimental.

Plans, progress and results are in [LOG.md](LOG.md).

## Run

```sh
flutter run -d <android-device-id>
flutter build apk --release --target-platform android-arm64
adb install -r build/app/outputs/flutter-apk/app-release.apk
```

Android builds target Java/Kotlin 21 and need a full JDK 21 or compatible
newer JDK (not a JRE-only install).

## Download and rebuild

Clone the private repository (GitHub access is required):

```sh
git clone https://github.com/DicedPingu/ASKAR.git
cd ASKAR
flutter pub get
flutter build apk --release --target-platform android-arm64
```

The APK is generated at
`build/app/outputs/flutter-apk/app-release.apk`. Build output, SDK paths, and
other machine-specific/generated files are intentionally not stored in Git.
To download a ready-made APK instead of building it, use a GitHub Release if
one has been published.

## Test

```sh
flutter test                                          # rules, AI, screens
dart run tool/selfplay.dart 60                        # AI vs AI quality table, 60 seconds
dart run tool/selfplay.dart 60 4 5                    # only variants 4 and 5
flutter test tool/screenshots.dart                    # screens as PNG in build/screenshots
```

## Layout

- `lib/engine/core.dart`: board, rules, move generation. No Flutter.
- `lib/engine/variants.dart`: tactical chess rules for the 17 maps.
- `lib/engine/ai.dart`: the computer opponent.
- `lib/game/campaign.dart`: experimental province ownership, recruitment, marching, and battles.
- `lib/game/campaign_store.dart`: saves for the experimental campaign.
- `lib/ui/campaign_screen.dart`: experimental province map and controls.
- `lib/ui/`: Android screens and drawing.
