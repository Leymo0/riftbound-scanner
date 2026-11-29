# Riftbound Scanner

A free Android app for keeping track of your **Riftbound** card collection and decks. Point your phone at a card and it reads it on the spot. No account, no subscription, and nothing leaves your phone.

**[⬇ Download the latest APK](../../releases/latest)**

---

## What it does

### 📷 Scan cards fast
- Tap anywhere on the camera to scan. You can keep tapping while earlier cards are still being read.
- Each scan shows the card's picture, its name and a confidence score: 🟢 90%+, 🟡 71–89%, 🟠 51–70%, 🔴 50% or lower.
- Tap **Wrong** to drop a bad read. Everything else goes into a tray, then **Add to bulk** puts it into your collection.
- Works offline. The app reads the code printed at the bottom of each card (e.g. `RAD • 005/167`) and the card name, and matches them against every Riftbound card.

### 🗂 Collection and bulks
- Keep several bulks: a binder, a trade box, a booster box, whatever you like.
- Browse your cards as a picture grid, with search and filters for type, champions, domain, set and rarity.
- Each card shows how many copies you have, how many your decks use, and whether a copy is **shared** between decks.
- Copy your collection as a card list or as a Piltover Archive code.

### 🃏 Decks
- **Scan a deck** step by step: Legend → Main deck (40) → Battlefields (3) → Sideboard (up to 10) → Runes (12). Legends, battlefields and runes go to their own slots automatically.
- **Paste a Piltover Archive deck code** to plan a deck and see exactly which cards you're missing.
- Choose which bulks a deck takes cards from, numbered in priority order. Free copies are used first; after that, copies other decks already use are **shared**.
- When you scan a card a deck was missing, a small **"Filled to [deck]"** note pops up.
- Pick a chosen champion. Neeko unlocks up to 3 extra legend slots.
- Legality checks:
  - 🛑 a stop sign marks an illegal deck: banned card, off-domain card, more than 3 copies, wrong slot, duplicate battlefield, or a sideboard over 10.
  - 🟠 an orange dot marks an unfinished deck: no legend, fewer than 40 main deck cards, missing battlefields, no chosen champion, or cards you don't own yet.
- A progress bar shows how much of the main deck + legend you own: red → orange → yellow → green, and **blue** when it's complete with at least 3 sideboard cards.
- Copy any deck back out as a Piltover Archive code.

## Installing

1. Open the **[latest release](../../releases/latest)** on your phone and download `riftbound-scanner.apk`.
2. Open the file. If Android asks, allow your browser or file manager to install unknown apps.
3. Give the app camera permission the first time you scan.

New versions install over the old one and keep your collection.

## Tips for good scans
- Fill the frame with one card and keep the bottom code line sharp and in the light.
- Use the torch button in dim rooms.
- Glare on foils can hide the code. Tilt the card slightly.

## Coming next
Grid scanning (up to 4×4 cards in one photo), opening packs with a card reveal, re-checking a whole bulk, trade and sale history, Piltover Archive-style sorting, and artwork recognition for hard-to-read cards.

---

<sub>Card data comes from the community Riftbound-Database project; card images load from Piltover Archive. Deck codes follow the open Piltover Archive format (Apache-2.0). Riftbound Scanner is a free fan project, not affiliated with or endorsed by Riot Games. Riftbound and League of Legends are trademarks of Riot Games, Inc.</sub>
