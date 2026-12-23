# Getting AURA onto an iPhone

You need an iPhone with iOS 17 or newer.

## Way 1: a Windows computer, free

Apple lets anyone run an app on their own iPhone, but with a free Apple Account it stops opening after 7 days. Installing it again over the old one renews it and keeps your tasks.

1. On the computer, install **iTunes** and **iCloud** from Apple's website, not from the Microsoft Store. Then install **Sideloadly** from https://sideloadly.io.
2. Connect the iPhone with its cable, unlock it, and tap **Trust**.
3. Drag `AURA.ipa` into Sideloadly, enter an Apple Account email, and press **Start**. Sideloadly asks for that account's password, because Apple only signs apps for a signed-in account. Sideloadly isn't made by Apple or by AURA, so a second Apple Account made just for this is the careful choice.
4. On the iPhone: **Settings > General > VPN & Device Management**, tap the account, then **Trust**.
5. If the iPhone asks for it: **Settings > Privacy & Security > Developer Mode**, turn it on and restart.
6. Open AURA, allow notifications, and try **Test a reminder** in its settings.

Repeat step 3 before each week is over. Don't delete the app first, because that deletes its tasks. Reminders may also stop once the 7 days are over.

## Way 2: a Mac, free

1. Install **Xcode** from the Mac App Store.
2. Download this repository. In a terminal inside it, run `brew install xcodegen && xcodegen generate`, then open `AURA.xcodeproj`.
3. In Xcode: **Settings > Accounts**, add your Apple Account.
4. Click **AURA** at the top of the file list, then **Signing & Capabilities**, and choose your name under Team. If the identifier is taken, change `com.sameerhossain.aura` to something of your own.
5. Connect the iPhone, choose it at the top of the window, and press the play button. Then do steps 4 and 5 of way 1.

The 7-day limit is the same.

## Way 3: TestFlight and the App Store, US$99 a year

This needs the Apple Developer Program: https://developer.apple.com/programs/enroll/. It also needs a Mac, or a build service that can sign apps.

1. Join the program. In Xcode, choose that team under Signing & Capabilities.
2. At https://appstoreconnect.apple.com, press **+ > New App** and choose AURA's identifier.
3. In Xcode, choose **Any iOS Device**, then **Product > Archive**, then **Distribute App > App Store Connect**.
4. **TestFlight:** add yourself under Internal Testing and install the TestFlight app on the iPhone. A test build lasts 90 days.
5. **App Store:** add screenshots, a description, a support address and a privacy policy address, answer the privacy questions, and press **Submit for Review**. Apple expects an app with accounts to let people delete their account inside the app. AURA does. The reviewer will need a backend address and a code to try sync.

## Syncing with Android

Follow part 4 of the setup guide in the Android project once. On the iPhone, open AURA's settings, choose **I have a code**, and enter the backend address and the code that the Android phone shows. Android needs AURA 1.2.0 or newer.
