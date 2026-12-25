# Riftbound Scanner

A free Android app for keeping track of your **Riftbound** card collection and decks. Point your phone at a card and it reads it on the spot. No account, no subscription, and nothing leaves your phone.

**[⬇ Download the latest APK](../../releases/latest)**

---

## What it does

### 📷 Scan cards fast
- Tap anywhere on the camera to scan. You can keep tapping while earlier cards are still being read.
- **Grid scanning**: lay out up to 16 cards (1×2, 1×3, 2×2, 3×2, 3×3, 4×3, 3×4, 4×4) and scan them all in one photo. Pick the layout from a small picture of each before you start.
- The camera fills the whole screen. The last 6 cards you scanned stack up on the right like a kill feed, newest on top, each with a confidence score: 🟢 90%+, 🟡 71–89%, 🟠 51–70%, 🔴 50% or lower.
- Tap **Session** (top left) or any card in the strip to see everything you scanned this session.
- The card outlines sit in the part of the screen nothing covers, and only text inside them is read.
- The card you scanned last gets quick buttons above the bottom bar: **−1**, **+1** and **Retake** (scan it again if it came up wrong).
- Above them, the scanner's **top 3 guesses** for that card. Tap one to count the scan as that card instead; −1 / +1 work on whichever is picked. When it's sure which card it is, the 2nd and 3rd are its alt art and overnumbered printings.
- Use **− / +** on any card in the session for stacked copies. **Wrong** lets you rescan just that card before moving on.
- **Legends only** (crown button, top right): while it's on, scans only match legends, so a legend can't come up as its champion unit.
- Works offline. The app reads the code printed at the bottom of each card (e.g. `RAD • 005/167`) and the card name, and matches them against every Riftbound card.
- Soft, cozy sound effects (you can turn them off).

### 🎁 Open a pack
- Scans exactly one booster's worth of cards. Special-art runes count; plain runes and tokens don't.
- Then the reveal: cards flip one by one, with the shiny ones saved for last.
- Select cards, tap a bulk, and watch them fly into it.

### 🗂 Collection and bulks
- Keep several bulks: a binder, a trade box, a booster box, whatever you like.
- Browse your cards as a picture grid, with search and filters for type, champions, domain, set and rarity.
- Each card shows how many copies you have, how many your decks use, and whether a copy is **shared** between decks.
- Newly added cards wear a **NEW** tag until you've seen them.
- Sort Piltover Archive-style: latest added, name, set number, cost, Might, rarity, copies or price. Filter by cost and Might too.
- **Rescan a bulk** to check it: before anything changes, you see what's missing and what's extra.
- **Add cards by typing**: the top 5 matches show up as you type, even with small typos. Tap one to fill it in.
- Mark cards as **traded, sold or removed**, and look back at everything in the **activity history**.
- Copy your collection as a card list or as a Piltover Archive code.

### 🃏 Decks
- **Scan a deck** step by step: Legend → Main deck (40) → Battlefields (3) → Sideboard (up to 10) → Runes (12). Legends, battlefields and runes go to their own slots automatically.
- **Add cards from a bulk**: open a deck, pick a bulk and tap its cards to add them to the main deck or sideboard (long-press takes one out). Turn on **Show not owned cards** to plan cards you don't have yet. Cards you own in a *different* bulk get a green outline; tap one to see which bulks have it.
- **Plan a deck from a code**: paste a Piltover Archive deck code, pick which bulks it may take cards from, and choose whether it may use cards other decks already use (**Use shared cards**, also a switch on the deck). **Missing** lists every card you still need, which other bulks have it, and what it costs.
- Choose which bulks a deck takes cards from, numbered in priority order. Free copies are used first; after that, copies other decks already use are **shared**.
- **Choose which version to use first**: drag Base card, Alt art, Overnumbered and Ultimate / Signed into the order you like, when you make a deck or any time on its page. They all count as the same card, and the deck takes your version 1 first, then 2, and so on. Each line shows which versions it uses.
- When you scan a card a deck was missing, a small **"Filled to [deck]"** note pops up.
- Pick a chosen champion. Neeko unlocks up to 3 extra legend slots.
- Legality checks:
  - 🛑 a stop sign marks an illegal deck: banned card, off-domain card, more than 3 copies, wrong slot, duplicate battlefield, or a sideboard over 10.
  - 🟠 an orange dot marks an unfinished deck: no legend, fewer than 40 main deck cards, missing battlefields, no chosen champion, or cards you don't own yet.
- A progress bar shows how much of the main deck + legend you own: red → orange → yellow → green, and **blue** when it's complete with at least 3 sideboard cards.
- Copy any deck back out as a Piltover Archive code, **for Rift Atlas** (paste it into Rift Atlas's deck import), or as a text list.

### 💲 Prices
- Every bulk, deck and missing list shows an estimated value.
- Turn on **Live TCGplayer prices** to download today's TCGplayer market prices (from tcgcsv.com). Nothing is downloaded until you turn it on or tap refresh; with it off, the prices that came with the app are used.
- Missing cards are priced at their cheapest printing.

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
Artwork recognition for cards whose code line is hard to read.

---

<sub>Card data comes from the community Riftbound-Database project and riftbound-tools (MIT); card images load from Piltover Archive. Deck codes follow the open Piltover Archive format (Apache-2.0). Riftbound Scanner is a free fan project, not affiliated with or endorsed by Riot Games. Riftbound and League of Legends are trademarks of Riot Games, Inc.</sub>
