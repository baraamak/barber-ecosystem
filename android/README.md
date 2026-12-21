# Android Beta 0.20
A limited, online Android WebView prototype of the existing hosted web application, not a production store release.
Java 17, Android Gradle Plugin 8.12.0, Gradle 8.13, min API 26, target/compile API 36.
Provisional package ID com.baraamak.barberecosystem — confirm ownership and naming before first store submission.
The native wrapper only loads the exact platform HTTPS origin/path; admin opens externally, no JS bridge,
no cleartext or file access, no third-party cookies. Photo picker and location request need real-device tests.
Email verification/magic links may open a separate browser; password login must be verified on device.
No purchase flows or store billing SDK, no push, no verified Android App Links, no app store submission.
CI produces debug APK for sideload testing and unsigned release APK/AAB (neither release is publishable as-is).
Keep release signing keys offline or in protected CI secrets; never commit them.
Run `gradle -p android :app:assembleDebug :app:bundleRelease :app:assembleRelease` with SDK 36.
Before store submission: final package/branding, device tests, release signing, account deletion workflow + external URL,
approved privacy policy/data safety forms, store screenshots, support details, content rating, store billing review,
developer accounts, closed testing if required, and store review. Do not promise approval.
