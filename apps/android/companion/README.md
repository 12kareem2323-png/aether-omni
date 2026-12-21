# Aether Omni for Android and Wear OS

Native Kotlin and Jetpack Compose. [Download and installation](../../../docs/Android.md) · [Published APKs](https://github.com/12kareem2323-png/aether-omni/releases/tag/android-v0.12.0)

Open **this directory** as a Gradle project. Its parent, [apps/android](..), is a separate Kotlin/JNA check for the Rust import library. The notebook has no JNI dependency on that experiment. It exchanges plain Markdown, linked drawings and ZIPs with the rest of the project.

## Local builds

Use JDK 17, the Android SDK and a current Android Studio or the command line. Review the SDK licences with the SDK Manager. Point `ANDROID_HOME` at that SDK, then run these commands from `apps/android/companion`.

```sh
sdkmanager "platforms;android-37.2" "build-tools;36.0.0" "build-tools;37.0.0" "platform-tools"
./gradlew :notebook:test :phone:assembleDebug :wear:assembleDebug :phone:lintDebug :wear:lintDebug
```

The default build is Lite. No model download is needed. To build the optional 64-bit ARM edition, use the same Git checkout with its `docs/model-licences` and `tests/trials` folders available. The staging script uses the Python standard library and checks pinned SHA-256 hashes.

```sh
python3 stage_topics.py
./gradlew -Ptopics=true :phone:assembleDebug :phone:assembleDebugAndroidTest
```

These builds use the same phone output path. Save one APK elsewhere before building the other flavour. Debug packages use a separate `.debug` application ID. Both applications use the same identity on different device types. Install only the correct APK for each device.

## Device tests

Use disposable emulator profiles. These tests create and edit sample notes. Pick the serial for each emulator from `adb devices`. Use a fresh test profile for an independent trial. The watch image must run Wear OS. To test Lite, remove `-Ptopics=true` and skip the model step.

```sh
./gradlew -Ptopics=true :phone:assembleDebug :phone:assembleDebugAndroidTest \
  :wear:assembleDebug :wear:assembleDebugAndroidTest
adb -s "$PHONE" install -r phone/build/outputs/apk/debug/phone-debug.apk
adb -s "$PHONE" install -r phone/build/outputs/apk/androidTest/debug/phone-debug-androidTest.apk
adb -s "$PHONE" shell am instrument -w io.github.kareem2323.aetheromni.debug.test/androidx.test.runner.AndroidJUnitRunner
adb -s "$WATCH" install -r wear/build/outputs/apk/debug/wear-debug.apk
adb -s "$WATCH" install -r wear/build/outputs/apk/androidTest/debug/wear-debug-androidTest.apk
adb -s "$WATCH" shell am instrument -w io.github.kareem2323.aetheromni.debug.test/androidx.test.runner.AndroidJUnitRunner
```

For manual checks, open a page in a book-style emulator, collapse to a cover-sized window, unfold and rotate into tabletop posture. Test the keyboard, a selected passage and a drawing across these changes. On a watch, enter a fresh task and show its code to the phone. Review, cancel, accept, scan it again and make sure no second copy appears. Test the **Aether** tile and **Quick capture** widget using the system pickers.

## How the pieces fit

- **notebook** owns the file and transfer formats, UTF-16 edit ranges, Markdown indexing, portable folder names, board codec, point-load calculation, QR framing and passage ranking. It runs in JVM tests without Android. The process-level writer serialises edits. A completed write only clears the matching version of a draft. The private store writes and flushes attachments before replacing the page. Each component is replaced independently. A multi-file update is not a database transaction.
- **phone** adapts to available space and Jetpack WindowManager folding features. The activity keeps navigation and in-memory ink separate from persisted pages. The capture widget and the optional Android notes shortcut open a blank editor that cannot select another page through its intent. Only an explicit Save writes that capture. The app checks the keyguard before displaying the input.
- **wear** owns its own notebook. Remote input, task review and a static Wear tile require no paired phone. A user-visible QR carries data in bounded chunks. It contains plaintext encoded for transport. The checksum guards against mixing frames and does not authenticate the sender. Transfer is one-way. A receipt prevents duplicate copies.
- **topics** adds the Apache-2.0 MiniLM embedding model with ONNX Runtime. Only this build packages the model. The standard and Lite APKs both use the same local database format. Model staging, the Kotlin bindings build and the demo website are separate processes.

## Release checks

The [GitHub workflow](../../../.github/workflows/android.yml) runs the JVM tests, compiles device tests and checks minified, unsigned releases. It does not store a private signing key. See the [emulator checks](../../../docs/Android.md#what-was-tested) for results from actual app sessions.

```sh
./gradlew :phone:assembleRelease :wear:assembleRelease :phone:lintRelease :wear:lintRelease
python3 verify_apk.py lite phone/build/outputs/apk/release/phone-release-unsigned.apk
python3 verify_apk.py wear wear/build/outputs/apk/release/wear-release-unsigned.apk
python3 stage_topics.py
./gradlew -Ptopics=true :phone:assembleRelease :phone:lintRelease
python3 verify_apk.py phone phone/build/outputs/apk/release/phone-release-unsigned.apk
```

Use the verifier at the matching Git tag when checking older published binaries. Add `--signed` to check the public Aether certificate. The verifier checks the actual merged permissions, min/target versions, ABIs, ZIP integrity, 16 KiB alignment, model bytes and licence files. Use your own signing key for a fork and a separate application ID for an independent distribution.

## Google Play release checks

The phone, tablet and foldable build uses the ARM64 model. Wear OS is a standalone second bundle. Both use one package name with different, increasing version codes. Lite stays a GitHub download. An AAB is an upload file. For a direct installation, use the appropriate APK from the release page.

Use [Google's bundletool 1.18.3](https://github.com/google/bundletool/releases/tag/1.18.3) with JDK 17. The verifier checks the downloaded JAR's SHA-256 before running it. The job checks both bundles without private credentials or a Play Console connection.

```sh
python3 stage_topics.py
./gradlew -Ptopics=true :phone:bundleRelease :wear:bundleRelease
python3 verify_play.py /path/to/bundletool-all-1.18.3.jar \
  phone/build/outputs/bundle/release/phone-release.aab \
  wear/build/outputs/bundle/release/wear-release.aab
```

For the 0.12.1 candidates, pass signed copies to the same command with `--signed` to check the JAR signatures and expected certificate. Verify the Play **app signing certificate** against the GitHub APK before relying on cross-channel updates. The upload certificate alone does not establish which key Play will use to deliver installs. Register any future separate upload certificate in the verifier independently of the APK certificate.

The [public Android privacy policy](https://12kareem2323-png.github.io/aether-omni/android-privacy.html) covers local storage, optional camera scanning, exports, speech providers and deletion. On 0.12.1, find it in **Library menu → Privacy policy** or on the watch in **Settings → Privacy policy**. Revisit the policy and Play declarations when permissions, dependencies or data flows change.

## Dependencies

AndroidX, Kotlin, Kotlin serialization, kotlinx.coroutines and ZXing supply the open-source UI and transfer code. See [the dependency notes](../../../docs/DEPENDENCIES.md) for the source projects and model licence. No Google Play Services, Firebase account, cloud AI or paid SDK is required by either app.
