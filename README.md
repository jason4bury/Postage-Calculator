<p align="center">
  <img src="assets/Postage-Calculator.png" alt="Postage Calculator icon" width="128">
</p>

# Postage Calculator

Work out the cheapest way to post a letter or parcel with Royal Mail.

![Version](https://img.shields.io/badge/version-v1.01-blue) ![Platform](https://img.shields.io/badge/platform-Windows-0078D6) ![PowerShell](https://img.shields.io/badge/PowerShell-5.1-5391FE) ![Licence](https://img.shields.io/badge/licence-MIT-green) ![Last commit](https://img.shields.io/github/last-commit/jason4bury/Postage-Calculator)

## ✨ Features

Postage Calculator is a PowerShell/WPF tool for working out UK Royal Mail postage prices. Type the weight, and the size if you know it, pick where it's going, and it tells you what size Royal Mail counts it as and what every service costs, cheapest first. It works without the internet.

- **The right size, worked out for you**: letter, large letter, small parcel or medium parcel in the UK; letter, large letter or parcel abroad. It says why it isn't a smaller size (*3 cm deep is over 2.5 cm*), and plainly when it's too big or too heavy for Royal Mail and why (*70 cm long is over 61 cm*).
- **Every service that takes it, cheapest first**: 2nd and 1st Class, Signed For, Tracked 48 and Tracked 24 (with and without a signature) and Special Delivery Guaranteed by 1pm (with £750, £1,000 or £2,500 cover), each with its price, how fast it is and its compensation cover. The cheapest is marked, and so is the cheapest with tracking.
- **Post Office or online**: prices for buying at the Post Office or with stamps, or online (Royal Mail website, Click & Drop), which is often cheaper for parcels. Tracked large letters up to 1 kg online are allowed for.
- **Abroad**: pick a country from a searchable list and it uses Royal Mail's zone (Europe 1, 2 or 3, World 1, 2 or 3) for International Standard. Jersey, Guernsey, Alderney, Sark and the Isle of Man are priced as the UK.
- **Click a row to copy its price**, ready to paste.
- **Prices tab**: every price list in full, International Standard by zone, and which countries are in which zone, with the date the prices are from.
- **Prices you can update**: the prices are in a plain `prices.json`. Put your own copy in your settings folder and it's used instead, so new Royal Mail prices don't need a new version.
- **Says when the prices may be old**: once the next 1 April or 1 October after the prices' date has come, a short note above the answer and on the Prices tab says they may be out of date, with a link to how to update them.
- **Light, dark or the same as Windows**, a Clear button by every box, slim scroll bars, Help (F1) and About. It remembers where you last sent to, Post Office or online, and the window's size and place.

## 🖼️ Screenshots

![Postage Calculator working out a large letter in the UK](docs/screenshots/main-window.png)

![Postage Calculator in the dark look](docs/screenshots/main-window-dark.png)

![A large letter to France](docs/screenshots/abroad.png)

![The Prices tab](docs/screenshots/prices.png)

## 📋 Requirements

- Windows 10 or 11.
- Windows PowerShell 5.1 (built into Windows) with .NET Framework 4.7.2 or later.
- No internet connection is needed.

## 📦 Installation

1. Download `Postage-Calculator-v1.01.zip` from the [latest release](../../releases/latest) and unzip it wherever you like to keep it.
2. Double-click **Postage Calculator.cmd** in the unzipped folder. It makes a **Postage Calculator** shortcut there and in the Start menu, and starts the tool. From then on, use the shortcut, the Start menu or a pinned taskbar button.

Nothing is installed and no Windows settings are changed. The shortcut runs the script with PowerShell's execution policy bypassed for that run only.

**From the repo:** clone it and double-click **Start Postage Calculator.cmd**.

### Why no exe

Home tools used to ship as PS2EXE exes, and antivirus programs (ESET among them) kept flagging those exes as generic trojans by mistake. A plain script and a shortcut give the same one-click start without the false alarms, and you can read exactly what runs.

### Build a release

Double-click **Build.cmd** in the repo folder. It reads `build.json`, checks every script for syntax errors and that `$script:AppVersion` matches the newest `CHANGELOG.md` entry, runs PSScriptAnalyzer if it's installed, copies the release files into `..\Builds\Postage Calculator v<version>\`, zips that folder for the GitHub release, refreshes `..\Builds\Postage Calculator.lnk` (what the Home Launcher starts) and scans the result with ESET's command-line scanner if it's installed.

`tools\` holds two scripts that aren't part of the release: `Test-Prices.ps1` checks the price sums against known answers (run it after changing the prices or `src\Postage-Prices.ps1`), and `Make-Icon.ps1 -Colour '#RRGGBB'` draws the icon in the app's colour.

## 🚀 Usage

1. Start Postage Calculator (the shortcut, the Start menu, or **Postage Calculator.cmd**).
2. Type the **weight** and pick **g** or **kg** (or type `1.5kg` or `300g`).
3. Type the **length, width and depth** in cm if you know them, any way round. Without them it's priced as the smallest size that takes the weight.
4. In **Where to?**, type part of a country's name (everyday names such as *US*, *Ireland* or *Holland* work too) and click it. The United Kingdom is at the top.
5. Pick **At the Post Office or with stamps** or **Online**.
6. Read the answer: the size it is, the cheapest service, the cheapest with tracking, and every service that takes it. **Click a row** to copy its price.
7. Open the **Prices** tab to see every price list in full.

Keyboard: Enter in Where to? picks the first country found; Escape empties it; Enter or Ctrl+C copies the price of the row you're on; F1 opens Help.

## ⚙️ Configuration

**Where settings live:** everything Postage Calculator stores is in `%APPDATA%\Postage Calculator\`. It stays on your PC and is never inside the repo or the `Builds\` folder, so rebuilding or updating can't touch it.

- `settings.json`: the look, where it was going last, Post Office or online, g or kg, and where the window was.
- `prices.json` (only if you make one): your own prices, used instead of the built-in ones.
- `Postage Calculator.log`: anything that went wrong.

**Settings** has the look (Light, Dark or the same as Windows, which is the start setting) and the prices file buttons.

### Updating the prices

Royal Mail usually changes its prices in April and October. The built-in prices are in `src\prices.json` (the release has it beside the script); this version's are **from 5 October 2026, checked 8 December 2026**.

To update them without a new version: **Settings → Open prices file**. The first time, that copies the built-in prices to `%APPDATA%\Postage Calculator\prices.json` and opens it in Notepad. Change the prices, and `pricesFrom` and `pricesFromDate` (such as `2027-04-01`) at the top, save, then click **Reload prices**. The out-of-date note goes by `pricesFromDate`. Each price is `[top of the weight band in grams, Post Office price, Online price]`; international prices have a list of six, one per zone. **Use the built-in prices** puts your copy aside (renamed, not deleted). If your file can't be read, the app says so and uses the built-in prices.

The country zones are in the same file, from Royal Mail's zone list as it stood when the prices were put in. If Royal Mail's website says otherwise, Royal Mail is right.

Postage Calculator isn't connected with or endorsed by Royal Mail. Check with Royal Mail or the Post Office before you rely on a price.

## 📝 Changelog

See [CHANGELOG.md](CHANGELOG.md).

## 📄 Licence

[MIT](LICENSE). Copyright (c) 2026 Jason Rhodes.

Created by Jason Rhodes, built with Claude (Anthropic).
