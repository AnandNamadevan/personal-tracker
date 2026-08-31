# Smart Reminder

A local, fully-offline reminder app for your phone. No account, no server, no
internet required — everything (parsing, storage, notifications) runs on the
device.

- **Reminders tab** — type free text like `today 4pm eat dosa` or
  `tomorrow 9:30am call mom` and it's parsed into a one-off reminder that
  fires at that exact time.
- **Weekly tab** — type things like `every monday 9am gym` (or just
  `monday 6pm laundry`) and it's saved as a reminder that repeats every week
  on that day/time, forever, until you delete or disable it.
- Every parsed reminder is shown in an editable confirmation sheet (title,
  date/time or weekday) before it's saved, so you can fix anything the
  parser got wrong.
- Reminders can be toggled on/off or swiped away to delete.

Text parsing is done entirely on-device with a small regex-based parser
(`lib/services/nlp_parser.dart`) — no API keys, no network calls.

## Project layout

```
lib/
  models/reminder.dart              Reminder data model + Hive adapter
  services/nlp_parser.dart          Offline text -> date/time/title parser
  services/notification_service.dart  Schedules local notifications
  services/reminder_repository.dart Local storage (Hive)
  widgets/confirm_reminder_sheet.dart Edit/confirm sheet before saving
  widgets/reminder_card.dart        List item UI
  screens/home_screen.dart          Tabs + compose bar
  main.dart                         App entry point
```

## Important: folder name has a space

This project currently lives in a folder called `mobile app` (with a space).
Android's Gradle build has a long history of breaking on paths containing
spaces on Windows. Before running `flutter create .` / `flutter build`,
rename the folder to something like `mobile-app` (no space) or move the
whole project to a path without spaces, e.g. `C:\dev\smart_reminder`.

## One-time setup

This machine doesn't have the Flutter SDK installed, so only the Dart/Flutter
source was generated — the native `android/` and `ios/` project folders still
need to be created by the Flutter tool itself.

1. **Install Flutter**: https://docs.flutter.dev/get-started/install
   (Windows). Run `flutter doctor` afterwards and resolve anything it flags
   (Android Studio + Android SDK is required to build/run on Android).

2. From this project folder, generate the missing native platform folders
   (this does **not** touch `lib/` or `pubspec.yaml`):

   ```
   flutter create .
   ```

3. Get packages:

   ```
   flutter pub get
   ```

4. **Add Android manifest entries** — open
   `android/app/src/main/AndroidManifest.xml` and add these permissions as
   direct children of `<manifest>` (above `<application>`):

   ```xml
   <uses-permission android:name="android.permission.POST_NOTIFICATIONS"/>
   <uses-permission android:name="android.permission.SCHEDULE_EXACT_ALARM"/>
   <uses-permission android:name="android.permission.USE_EXACT_ALARM"/>
   <uses-permission android:name="android.permission.RECEIVE_BOOT_COMPLETED"/>
   <uses-permission android:name="android.permission.VIBRATE"/>
   ```

   And add this receiver as a direct child of `<application>` (so scheduled
   reminders survive a phone reboot):

   ```xml
   <receiver
       android:exported="false"
       android:name="com.dexterous.flutterlocalnotifications.ScheduledNotificationBootReceiver">
     <intent-filter>
       <action android:name="android.intent.action.BOOT_COMPLETED"/>
       <action android:name="android.intent.action.MY_PACKAGE_REPLACED"/>
       <action android:name="android.intent.action.QUICKBOOT_POWERON"/>
     </intent-filter>
   </receiver>
   ```

5. Plug in your Android phone (with USB debugging enabled) or start an
   emulator, then run:

   ```
   flutter run
   ```

   On first launch, allow the notification permission prompt, and allow
   "alarms & reminders" if Android asks for exact-alarm permission — both
   are required for reminders to fire at the exact time.

6. To install a standalone APK on your phone without a cable each time:

   ```
   flutter build apk --release
   ```

   The APK will be at `build/app/outputs/flutter-apk/app-release.apk` — copy
   it to your phone and install it directly.

## Notes / things you can tune

- Default time when none is mentioned in the text: 9:00 AM
  (`lib/services/nlp_parser.dart`).
- Notification channel name/importance: `lib/services/notification_service.dart`.
- The parser understands: `today`, `tomorrow`, weekday names, `4pm`,
  `4:30pm`, `16:00`, `noon`, `midnight`, simple numeric dates (`20/08`,
  `20-08-2026`) and `20 aug` / `aug 20`. Anything it can't confidently parse
  falls back to sensible defaults, and you always get to review/edit before
  saving.

## Troubleshooting

- If `flutter pub get` resolves a much newer `flutter_local_notifications`
  than the `^17.2.2` pinned here and you get build errors in
  `lib/services/notification_service.dart` (e.g. a renamed permission
  method), check that package's changelog — the request/permission method
  names occasionally change between major versions; the scheduling logic
  itself (`zonedSchedule`, `matchDateTimeComponents`) has been stable for a
  long time.
- If reminders don't fire at the exact minute on newer Android versions,
  double check the app has "Alarms & reminders" permission under
  Settings → Apps → Smart Reminder → Alarms & reminders.
