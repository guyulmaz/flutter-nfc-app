# flutter-nfc-app

flutter demo application to connect IsoDep iso 14443-4 cards via platform specific android nfc code

only android nfc functionality is added. 

Mifare Desfire free getVersion command reading is implemented. 

| Read card | History |
| --- | --- |
| <img src="docs/read-card.png" width="270" alt="Details of a DESFire EV3 card"> | <img src="docs/history.png" width="270" alt="List of cards read earlier"> |

Drawn from sample data, not real cards.

## Supported cards

The "read card" button shows what a card tells without a key:

| Card | Shown |
| --- | --- |
| Mifare Desfire | Generation, capacity, production date, application IDs, free memory |
| Mifare Ultralight, NTAG | Exact type and capacity |
| Mifare Classic | Size, sectors and blocks. Some phones cannot access these cards, then the type is a guess from the SAK. |
| Payment cards | Names of the payment applications only. The app never asks for the card number. |
| Other ISO 14443-4 cards | UID and protocol data |
| FeliCa | System code |
| NFC-V (ISO 15693) | Memory size |

Every card also shows its UID, and its NDEF content if it has any. Some cards give a new random UID each time. Some Desfire cards need a key for their application list. 125 kHz cards do not work, because phones only have a 13.56 MHz reader.

The app only reads. It never writes to a card.

## History

Cards read with "read card" are saved on the phone, up to the latest 500. From the history screen you can share them as a CSV file or delete them. UIDs can identify a person, so share the file with care.

## Notes

The card stays connected between calls to MainActivity over the method channel, so you can send as many APDU commands as you like without losing the card's state. For example, you can send a card's responses to a host from Dart, then send the host's next commands to the card, so a host can manage the card remotely.

The app uses Android's reader mode and targets Android 17 (API 37). It runs on Android 7 and newer.

## Getting Started

Needs Flutter 3.50 or newer, the Android SDK and a phone with NFC (an emulator has none).

```
flutter pub get
flutter test
flutter run
```

Hold an ISO 14443-4 card against the phone, then press a button. Keep the card in place while you send commands.

For help getting started with Flutter, view the online
[documentation](https://docs.flutter.dev/).

## Automatic builds

GitHub Actions checks, tests and builds the app on every push to `master` and every pull request. The APK is under the run's artifacts. Pushing a tag such as `v1.0.0` also publishes it as a release.

These APKs are signed with a temporary debug key that differs for each build, so uninstall the old one before installing a new one. That also deletes the history. Add your own signing key before you distribute the app.
