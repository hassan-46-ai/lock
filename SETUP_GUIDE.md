# Lock: complete setup guide (Windows, step by step)

Take your time. Do the parts in order. Each part ends with a **check** so you know it worked.
Total time: about 2 to 3 hours the first time (most of it is downloads).

What you need: a Windows PC with about 20 GB free, an Android phone (Android 8 or newer, with a
fingerprint or face unlock set up), a USB cable, a Google account, and a stable internet connection.

---------------------------------------------------------------------------------------------------
## PART 1. Install the tools

### 1.1 Android Studio (gives you the Android pieces Flutter needs)
1. Download Android Studio from https://developer.android.com/studio and install it (keep all defaults).
2. Open it once. The setup wizard downloads the Android SDK. Let it finish.
3. In Android Studio: **More Actions > SDK Manager > SDK Tools** tab. Tick **Android SDK Command-line Tools (latest)** and click OK.

### 1.2 Flutter
1. Download the Flutter SDK for Windows from https://docs.flutter.dev/get-started/install/windows
2. Unzip it to `C:\src\flutter` (not "Program Files": it needs a folder without spaces or special permissions).
3. Add Flutter to your PATH: press the Windows key, type **environment variables**, open
   "Edit the system environment variables" > **Environment Variables** > under "User variables" select **Path** > **Edit** > **New** and add `C:\src\flutter\bin`. Click OK on everything.
4. Open a NEW PowerShell window and run:

       flutter doctor --android-licenses      (type y and Enter to every question)
       flutter doctor

   **Check:** `flutter doctor` shows green ticks for Flutter and Android toolchain. (Visual Studio, Chrome
   and Windows desktop may show warnings: ignore them, you only need Android.)

### 1.3 Node.js and the Firebase tools
1. Install Node.js (LTS version) from https://nodejs.org
2. In a NEW PowerShell window:

       npm install -g firebase-tools
       dart pub global activate flutterfire_cli

3. If PowerShell later says `flutterfire` is not recognised, add this folder to your PATH the same way as in 1.2:
   `C:\Users\<YourName>\AppData\Local\Pub\Cache\bin`, then open a new PowerShell.

**Check:** `firebase --version` and `flutterfire --version` both print a version number.

### 1.4 Prepare your phone
1. Settings > About phone > tap **Build number** 7 times (this turns on Developer options).
2. Settings > Developer options > turn on **USB debugging**.
3. Plug the phone into the PC, tap **Allow** on the phone's "Allow USB debugging?" prompt.
4. Make sure the phone has a fingerprint or face unlock enrolled (Settings > Security). The app's
   biometric unlock needs it.

**Check:** run `flutter devices`. Your phone appears in the list.

---------------------------------------------------------------------------------------------------
## PART 2. Create the app and copy the files in

1. Make a folder for your projects, for example `C:\dev`, and open PowerShell there:

       cd C:\dev
       flutter create --org com.example --project-name lock --platforms android lock
       cd lock

2. Unzip **lock.zip** somewhere (for example your Desktop). Copy files into `C:\dev\lock`
   (when Windows asks, choose **Replace the files in the destination**):

   | From the zip                                       | Copy it to (inside C:\dev\lock)                                          |
   |----------------------------------------------------|-----------------------------------------------------------------------------|
   | `pubspec.yaml`, `analysis_options.yaml`            | the project folder itself (replace)                                         |
   | `dart_test.yaml`, `firestore.rules`, `firebase.json` | the project folder itself                                                 |
   | the whole `lib` folder                             | replace the existing `lib` folder completely                                |
   | the whole `test` folder                            | replace the existing `test` folder completely                               |
   | `android_overrides\MainActivity.kt`                | `android\app\src\main\kotlin\com\example\lock\MainActivity.kt` (replace)   |
   | `android_overrides\styles.xml`                     | `android\app\src\main\res\values\styles.xml` (replace) AND `android\app\src\main\res\values-night\styles.xml` (replace; create the folder if it is missing) |
   | `SETUP_GUIDE.md`, `ARCHITECTURE.md`, `README.md`   | the project folder (just for reference)                                     |

3. Edit `android\app\src\main\AndroidManifest.xml` (open it in Notepad or VS Code):
   - Right under the line that starts with `<manifest`, add these two lines:

         <uses-permission android:name="android.permission.INTERNET"/>
         <uses-permission android:name="android.permission.USE_BIOMETRIC"/>

   - In the `<application` tag, add these two attributes:

         android:allowBackup="false"
         android:fullBackupContent="false"

4. Edit `android\app\build.gradle.kts` (older projects: `build.gradle`). Find the line with
   `minSdk = flutter.minSdkVersion` and change it to `minSdk = 24`
   (older file: `minSdkVersion 24`).

5. In PowerShell (inside `C:\dev\lock`):

       flutter pub get

   **Check:** it ends with "Got dependencies!" without red errors. (Errors about Firebase packages: see Part 8.)

---------------------------------------------------------------------------------------------------
## PART 3. Create your Firebase project

### 3.1 In the browser (https://console.firebase.google.com)
1. Click **Create a project** (or "Add project"). Name it, for example, `lock-prod`.
   You can turn Google Analytics **off**: the app does not need it.
2. **Build > Authentication > Get started > Sign-in method > Email/Password > Enable > Save.**
3. **Build > Firestore Database > Create database.**
   - Choose a location near your users (you cannot change it later; for Egypt, a Europe location such as `eur3` or `europe-west` is a good choice).
   - Choose **Production mode** (do NOT choose test mode).
4. (Recommended) **Project settings (gear icon) > Usage and billing**: set a budget alert so you are warned about unexpected costs. The free plan is plenty for personal use.

### 3.2 Connect the app (in PowerShell, inside C:\dev\lock)

    firebase login
    flutterfire configure --platforms=android

- Pick the project you just created.
- When asked for the Android package name, it should show `com.example.lock`. Accept it.
- It **replaces** `lib\firebase_options.dart` and adds `android\app\google-services.json`.

**Check:** open `lib\firebase_options.dart`: it now contains your project's id and keys (no longer a placeholder).

### 3.3 Publish the security rules (very important)

    firebase use --add          (choose your project, give it the alias "default")
    firebase deploy --only firestore:rules

**Check:** the command says "Deploy complete". In the console, Firestore > **Rules** tab shows the rules
that start with `rules_version = '2';` and mention `validRecord`.

What the rules do: each user can only read and write their own data; documents may only contain the
encrypted fields the app uses; records can never be hard-deleted; versions can only go forward.

---------------------------------------------------------------------------------------------------
## PART 4. First run on your phone

    flutter test --exclude-tags sqlite
    flutter run

- The first build takes several minutes. Later builds are fast.
- **Check:** the Lock sign-in screen appears on your phone.

### 4.1 If you get "permission denied" or "App Check" errors
The app turns on Firebase App Check (it makes Firebase accept requests only from your real app).
In debug builds it uses a **debug token** that you register once:

1. Run `flutter logs` (or `adb logcat`) while the app starts. Look for a line like
   `Enter this debug secret into the allow list in the Firebase Console for your project: 1234-abcd-...`
2. Firebase console > **Security > App Check > Apps** tab > your Android app > three-dot menu >
   **Manage debug tokens** > add the token.
3. Keep that token private. Delete it from the console when you no longer need it.

Note: App Check starts in "monitoring" mode and does not block anything until you press **Enforce**
(Part 6.5). Do not enforce until your app works with it.

---------------------------------------------------------------------------------------------------
## PART 5. Test it properly (15 minutes, do all of these once)

1. **Create account**: tap "Create an account" with an email and a long password. Then choose a vault
   passphrase of at least 8 characters (different from the account password; longer is safer, for example 3 or 4 random words). Write the **recovery key** on paper. Tick the box, continue.
2. **Add a password**: tap **+**, type "Test", keep the generated password, Save. It appears in the list.
3. **Edit it**: tap the account, press **Edit account**, change the password, Save. Open
   **Password history**: you should see version 1 and 2. Press **Restore** on version 1.
4. **Import** (Settings tab > "Import passwords I already have"): paste this and press Preview, then Import:

       name,url,username,password
       Netflix,https://netflix.com,me@mail.com,hunter2hunter2

5. **Lock and biometrics**: Security tab > Lock now. Unlock with your fingerprint.
6. **Offline**: turn on airplane mode, add an account. The dashboard shows "Offline · 1 pending".
   Turn airplane mode off: within a few seconds it shows "Synced".
7. **Second device / restore**: install the app on another phone (or sign out and back in on this
   one). Sign in, enter your vault passphrase (or the recovery key). Your accounts appear.
8. **Look at the cloud**: Firebase console > Firestore > `users` > your id > `records`. You must see
   only random-looking text (`p`, `d`, `n`, `c`, `t`) and NO names, usernames or passwords.
   If you ever see readable passwords there, stop and tell me.
9. **Wrong passphrase**: enter it 5 times wrongly. The app makes you wait 30 seconds.

---------------------------------------------------------------------------------------------------
## PART 6. Getting ready to publish (release)

### 6.1 Create your signing key (once, keep it forever)

    keytool -genkey -v -keystore C:\dev\lock-upload.jks -keyalg RSA -keysize 2048 -validity 10000 -alias upload

(`keytool` is inside Android Studio's JDK. If PowerShell cannot find it, use the full path:
`"C:\Program Files\Android\Android Studio\jbr\bin\keytool.exe"`.)
Answer the questions and **write down the password**. Back the `.jks` file up in two safe places.
**Never** put it in the project folder or share it.

Create `android\key.properties` (this file stays on your PC only):

    storePassword=YOUR_PASSWORD
    keyPassword=YOUR_PASSWORD
    keyAlias=upload
    storeFile=C:\\dev\\lock-upload.jks

Follow the official "Sign the app" steps to make `android\app\build.gradle.kts` read this file:
https://docs.flutter.dev/deployment/android#sign-the-app (it is a short copy-and-paste edit).

### 6.2 Build

    flutter build appbundle --release

The file is at `build\app\outputs\bundle\release\app-release.aab`.
To try the release build directly on your phone first: `flutter build apk --release` then `flutter install`.

### 6.3 Give Firebase your release fingerprint (needed for Play Integrity / App Check)
1. Get the SHA-256 of your upload key:

       keytool -list -v -keystore C:\dev\lock-upload.jks -alias upload

   Copy the line that says `SHA256:`.
2. Firebase console > Project settings > Your apps > your Android app > **Add fingerprint** > paste it.
3. After you upload to Google Play (6.4), Play re-signs your app with its own key. In Play Console >
   **Test and release > Setup > App signing**, copy the **App signing key certificate SHA-256** and add
   that to Firebase the same way. **Release builds installed from Play will only pass App Check if this one is added.**

### 6.4 Google Play Console
1. Create a developer account at https://play.google.com/console (a one-time registration fee applies;
   identity verification can take days, so start early).
2. **Create app** > fill name, language, "App", "Free".
3. Fill the required forms: **App content** (privacy policy URL, ads: none, app access, content rating
   questionnaire, target audience, **Data safety**: you collect email address and encrypted user content; data is encrypted in transit and at rest; users can request deletion).
4. Write a short **privacy policy** and host it on a public web page (a free GitHub Pages page works).
   Say plainly: passwords are encrypted on the device, the developer cannot read them, the only
   personal data collected is the sign-in email.
5. Upload the `.aab` first to **Internal testing**, add your own email as a tester, install from the
   Play link, and repeat the Part 5 checklist on that build. Only then promote to Production.
6. Google may require a period of closed testing with a number of testers before production for new
   personal developer accounts. The Play Console will tell you the current rule.

### 6.5 Turn App Check on (last step)
1. Firebase console > **Security > App Check > Apps**: register your Android app with the
   **Play Integrity** provider (it may ask you to link the Play Console / Google Cloud project).
2. Install the Play build on a real phone and use it for a day.
3. App Check > **APIs** tab > **Cloud Firestore** and **Authentication** > check "Verified requests"
   looks healthy, then press **Enforce**. If the app stops working afterwards, un-enforce, find the cause
   (usually a missing SHA-256 from 6.3), fix and enforce again.

---------------------------------------------------------------------------------------------------
## PART 7. Keep it safe
- **Recovery key + vault passphrase**: if both are lost, nobody can recover the data. That is the price of
  "even the developer cannot read it". Tell users this clearly.
- Never commit `key.properties`, the `.jks` file or debug tokens to GitHub.
- Do not disable the Firestore rules, and never switch Firestore to "test mode".
- Before each release: `flutter analyze` and `flutter test --exclude-tags sqlite` must pass.
- Update dependencies carefully (`flutter pub outdated`), re-run the tests and the Part 5 checklist.
- Back up the vault passphrase policy for your users: it cannot be changed in this version.

---------------------------------------------------------------------------------------------------
## PART 8. If something goes wrong

| What you see | What to do |
|---|---|
| `flutter pub get` complains Firebase packages do not match | Run `flutter pub upgrade --major-versions`. All Firebase packages must be the same generation. |
| Red error mentioning `androidProvider` or `AndroidProvider` in `lib/app_check.dart` | Your firebase_app_check is newer. In that file, delete the `androidProvider:` lines and remove the `//` in front of the three `providerAndroid` lines. |
| "Firebase is not set up yet" on start | You skipped `flutterfire configure` (Part 3.2). |
| App crashes right away when asking for biometrics | MainActivity.kt or styles.xml was not replaced (Part 2 step 2). |
| `minSdkVersion` error during build | Part 2 step 4. |
| "Missing or insufficient permissions" | Rules not deployed (3.3), or App Check is enforced but this build has no registered token (4.1 / 6.3). |
| Sign-in works but unlock says "Wrong passphrase" | You are using the account password. The vault passphrase is the separate one from setup. Or use the recovery key. |
| Gradle / Kotlin / "Android Gradle plugin" version errors | Run `flutter upgrade`, then `flutter clean` and `flutter pub get`. |
| SQLite tests fail with "Failed to load dynamic library" | Windows has no sqlite3.dll for tests. Use `flutter test --exclude-tags sqlite`. |
| Phone not found by `flutter devices` | Re-plug the cable, re-allow USB debugging, try another cable/port. |
| Anything else | Copy the full red error text and send it to me. |

---------------------------------------------------------------------------------------------------
## A note on fonts
The headings use the serif font Cormorant Garamond and the text uses Manrope. The app downloads them from
Google Fonts the first time it runs with internet and then keeps them. Without internet on the very first
run, Android's default font is used until they download.

---------------------------------------------------------------------------------------------------
## PART 9. Using the app

- **Add**: the big **+** button. A strong password is generated for you; tap the key icon to regenerate, or type your own.
- **Edit**: open an account and press **Edit account** (or long-press a card, or use the ⋯ menu > Edit).
  Changing the password keeps the old one in history, encrypted with its own key.
- **Import existing passwords**: Settings > Import passwords I already have. Delete the exported CSV file afterwards.
- **Copy**: the copy icon on a card. The clipboard is cleared automatically (default 30 seconds, configurable in Security).
- **Search**: tap the search bar on the home screen. A full search screen opens and results appear above the keyboard as you type (several words work, e.g. "git alice"). Tap a result to open it; tap Back to return to your search.
- **Filter / favorites**: Filter button on the home screen; favorites via the ⋯ menu.
- **Tour**: Settings > How Lock works replays the introduction shown on first launch.
- **Auto-lock and biometrics**: Security tab.
