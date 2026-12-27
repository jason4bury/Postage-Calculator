# Changelog

All notable changes to this project are documented here. The format follows
[Keep a Changelog](https://keepachangelog.com/en/1.1.0/), with versions numbered
`<major>.<minor>` and a two-digit minor (v1.00, v1.01 ... v1.10) to match the release folder names.

## [Unreleased]

## [1.04] - 2026-12-27

### Changed
- **Help** has a new look, like Download Queue Board's: buttons along the top for each topic (Getting started, Working it out, Prices and More), a big title for the page, headings in the app's colour, and lists with bullets and numbers so the steps are easier to follow. The wording is the same, just grouped into pages.

## [1.03] - 2026-12-26

### Changed
- Behind the scenes only: notes in the code now explain each place where the app ignores a problem on purpose (for example when it can't read the Windows light or dark setting, it simply uses the light look). Nothing works differently.
- Easier-to-see scrollbars in the light look: the scrollbar handle is darker, so it stands out from the page. The dark look is unchanged.

## [1.02] - 2026-12-25

### Changed
- **Help** now names every button: the Work it out tab, Clear weight and size, and At the Post Office or with stamps.

## [1.01] - 2026-12-08

### Changed
- The window opens bigger: 1440 x 960 (was 1320 x 880), or as big as the screen allows. A saved size smaller than that gives way to it.

## [1.00] - 2026-12-08
First release.

### Added
- Work it out: type the weight (g or kg, or typed as 1.5kg), the size in cm if you know it (any way round) and where it's going, and pick Post Office or stamps, or Online.
- The Royal Mail size it is: letter, large letter, small parcel or medium parcel in the UK; letter, large letter or parcel abroad. It says why it isn't a smaller size, and plainly when it's too big or too heavy and why.
- Every service that takes it, cheapest first, with price, how fast, compensation cover and the size it goes as: 2nd and 1st Class, 2nd and 1st Class Signed For, Tracked 48 and Tracked 24 (with and without a signature) and Special Delivery Guaranteed by 1pm (£750, £1,000 and £2,500 cover). The cheapest and the cheapest with tracking are marked and shown at the top. Tracked large letters up to 1 kg when bought online.
- Abroad: International Standard by Royal Mail zone (Europe 1, 2, 3, World 1, 2, 3), with a searchable country list that also finds everyday names (US, Ireland, Holland, Czechia). Jersey, Guernsey, Alderney, Sark and the Isle of Man are priced as the UK.
- Click a row (or Enter, or Ctrl+C) to copy its price.
- Prices tab: every price list in full, International Standard by zone for Post Office and online, and which countries are in which zone, with "Prices from 5 October 2026 (checked 8 Dec 2026)".
- A calm one-line note above the answer and on the Prices tab when the prices may be out of date (once the next 1 April or 1 October after the prices' date has come; Royal Mail usually changes prices then), with a How to update link that opens Help at Updating the prices. No pop-ups. The date is pricesFromDate in prices.json.
- Prices in prices.json; a copy in %APPDATA%\Postage Calculator is used instead, with Open prices file, Reload prices and Use the built-in prices in Settings.
- Remembers where it was going last, Post Office or online, g or kg, and the window's size and place (a saved size smaller than the start size gives way to it).
- Light, dark or the same as Windows (the start setting), a Clear button by every box, slim scroll bars, Help (F1) and About.
- tools\Test-Prices.ps1 checks the price sums against known answers.
