# Run, check and debug the JalLink app (Windows)

## 1. One-time setup (about 10–20 minutes)
1. Open the folder `Documents\JalLink` in File Explorer.
2. Click the address bar, type `powershell`, press Enter. A PowerShell window opens in that folder.
3. Run:
   ```
   powershell -ExecutionPolicy Bypass -File .\setup.ps1
   ```
4. Answer `y` to every Android licence question.
5. At the end you should see `No issues found!` from the code check and `All tests passed!` from the tests.
   If you see errors instead, copy the whole window text and send it to Claude.

## 2. Open the app
### Option A: on your Android phone (recommended, fastest)
1. Phone: Settings › About phone › tap **Build number** 7 times (turns on Developer options).
2. Settings › System › Developer options › turn on **USB debugging**.
3. Connect the phone with a USB cable, tap **Allow** on the phone.
4. In PowerShell:
   ```
   cd mobile
   flutter devices        # your phone should be listed
   flutter run
   ```
   The first build takes 3–8 minutes. Later builds take seconds.

### Option B: emulator
1. Open Android Studio › More actions › **Virtual Device Manager** › Create device › Pixel 8 › Next › Finish.
2. Press ▶ next to the device to start it.
3. In PowerShell: `cd mobile`, then `flutter run`.

### Option C: VS Code (you already have it)
1. Install the **Flutter** extension (Extensions › search "Flutter" › Install).
2. File › Open Folder › `Documents\JalLink\mobile`.
3. Pick the device at the bottom-right of the window, then press **F5**.

## 3. Check it works (5 minutes)
Phone needs internet on first launch (fonts download once).

**Customer**
| Do this | You should see |
|---|---|
| Login: keep "I need water", type `9876543210`, tap "Send the code →" | Verify screen with 4 boxes, a number keypad and "Resend in 0:30" |
| Tap "Use demo code" (fills `1234`) › Verify and continue | Delivery address screen |
| Type a wrong code (e.g. `1111`) › Verify | Red box "That code is not right" with "Continue offline" (opens the demo returning customer) |
| Tap the map card › Allow, pick floor 1st › Save | Home "No active delivery scheduled" with 4 tiles |
| Find Delivery Partner › Ramesh Patel › Choose Ramesh | Choose a plan, Standard pre-selected |
| Continue › Review and pay | Bill: ₹749, instant discount −₹37, credit −₹125, You pay ₹587 |
| Tap "Support the person who invited you" | Bill changes to ₹624 and "Neha Shah" appears |
| Pay › Pay with Google Pay | "Your plan is active" |
| Set delivery days › Save | Home now shows My Delivery Partner, Choose Your Service, Choose Your Plan, Next Delivery, My Plan, Bulk Order |
| Home › "Skip Tomorrow's Delivery" | Asks to confirm, then shows "Tomorrow Skipped" (tap again to undo) |
| My Benefits | Total Referral Benefit ₹125 / ₹380 / ₹255, Levels Given 2 / 3, Received 7 / 10 |
| My Benefits › Give a Level › Continue › pick Pooja Desai › Send Request › WhatsApp › Send Request | Back on My Benefits; Levels Given 3 / 3 |
| My Benefits › purple "New Level Request" › Accept | "Referral Level Saved!" › Done; Received 8 / 10 |
| My Plan | Standard Plan, bottles remaining, My Referral Benefits, Next Plan Estimate ₹749 − ₹125 = ₹624 |
| Business › Electrician | 5 shops with Call and WhatsApp; tap one for Business Details |
| Account › My Profile › Business Profile › Save Business Details | Listing preview with "How this helps you?" |

**Delivery partner**
| Do this | You should see |
|---|---|
| Account › Logout › choose "I deliver water" › number › Use demo code | Today: On Duty, Today's Earnings, Orders Summary tiles, My Customers chips, order rows |
| Tap the gold "My Team today" strip | My Team: Team Members and Assign Delivery tabs |
| Back › order 01 Aarav Patel › QR | Confirm delivery; tap the box to simulate a scan › Mark delivered |
| Back on Today | Aarav shows "Processing", Processing money went up ₹22 |
| My Wallet › Withdraw › Max › Withdraw › Confirm & Withdraw | Available Balance goes down; Withdrawal History shows "Processing" |
| My Benefits › Refer a Delivery Partner › Copy | "Code copied" |
| Bottom of Today › Demo view: Rider | The same screens as a rider in Ramesh's team (no Team strip) |
| Switch "Demo: rider" | Team strip and money disappear; Wallet tab says paid by fleet owner |

If every row matches, the app is working.

## 4. Debugging
While `flutter run` is running, in the same window:
- `r` = hot reload (see code changes in 1 second, keeps your place)
- `R` = hot restart (starts the app again)
- `d` / DevTools link = inspector, logs, performance
- `q` = quit

Useful commands (inside `mobile`):
| Command | Use it when |
|---|---|
| `flutter doctor -v` | Anything about setup, Android SDK, Java, licences |
| `flutter analyze` | Lists every code error with file and line, without building |
| `flutter test` | Runs the bill/referral rule tests |
| `flutter clean` then `flutter pub get` | Strange build errors after changes |
| `flutter logs` | See app logs from the phone |
| `flutter run --release` | Check real speed (debug mode is slower on purpose) |

## 5. Common problems
| Message | Fix |
|---|---|
| `flutter is not recognized` | Close PowerShell and open a new one (PATH was just updated). Or run `C:\src\flutter\bin\flutter` directly. |
| `Android license status unknown` | `flutter doctor --android-licenses`, answer `y` |
| `Unable to locate Android SDK` | Open Android Studio once, let it install the SDK, then `flutter config --android-sdk "%LOCALAPPDATA%\Android\Sdk"` |
| `No supported devices connected` | Phone: allow USB debugging prompt; try another cable; `flutter devices` |
| Gradle / Java version error | `flutter config --jdk-dir "C:\Program Files\Android\Android Studio\jbr"` |
| Fonts look plain or a `google_fonts` error | Phone has no internet on first launch; connect and restart |
| Red error screen in the app | Read the first line; it names the file and line. Send it to Claude. |
| `git` not found during setup | Install Git from git-scm.com, then run setup again |

## 6. What to send Claude if something fails
1. The output of `flutter doctor -v`
2. The output of `flutter analyze` (from inside `mobile`)
3. A screenshot or the text of the error
