# Status

## Tested automatically

- **Server rules, on real Postgres 17 (175 checks):** accounts, levels, parties, limits, random teams and roles, phases, GPS jitter, boundary, disconnects, objectives, sabotage, all ten items, radio disruption, tagging, Last Chance, extraction, win conditions, rewards paid once, achievements, and what each team can and cannot see.
- **Edge Functions:** type-checked; safe-spot selection is unit tested.
- **App (41 tests):** every puzzle, a match ending or a player being caught while a sheet is open, a lost connection while a puzzle is sent, double taps, and the main screens in English and Bulgarian, driven by answers captured from the real rules, including a small phone with large text.
- **Live server (19 checks, 24 December 2026):** sign-in, profiles, party by code, live updates, real map spots, starting a match, positions, picture upload and access limits, using `supabase/tests/live_check.ts`.
- **One full match on the live server (24 December 2026):** four simulated phones played preparation, photo clue, hunt, sabotage, clue box, shop, decoy, seven kinds of puzzle, tagging, extraction, results, rewards and history, using `supabase/tests/full_match.ts`. 728 position reports, none failed, typical answer 0.1 s.
- **APK:** every GitHub build checks that the finished APK contains the permissions the game needs.

## Not tested yet

These need an email sender, a LiveKit project or real phones:

- Sign-up emails and password reset. Email codes are switched off, because the free Supabase plan cannot send them until an SMTP server is added. Until then "Forgot password" does not work.
- Radio audio between phones.
- GPS, Bluetooth, vibration, camera and QR scanning on hardware.
- Behaviour with the screen off (including alerts on a locked phone), and battery use.
- A full match with 4 or more people.
- Anything on iOS. It has never been compiled.

## Known limits

- **A 2 metre tag cannot be measured exactly.** Phone GPS is usually off by 3 to 10 metres. The server accepts a tag within 2 m plus up to 4 m for reported GPS error, or within 10 m when Bluetooth also shows the phones are close. It needs two good fixes from both players. Tune `tag_*` in `game.config` after a field test. Objectives allow 5 m plus up to 3 m.
- **Backgrounding:** iPhones cannot broadcast the Bluetooth code usefully while the app is in the background, so tags then rely on GPS.
- **Radio ping:** the confirm step during a disruption is enforced by the app. A modified app could talk without creating the ping. It still could not hear the other team.
- **Preparation:** the app warns a Killer who moves. No app can physically stop them.
- **Map data for safe spots** is downloaded by the host's phone, because the free public map server refuses cloud servers.
- **Safe spots** come from OpenStreetMap walking paths and may be wrong. The host must check them. A match cannot start with fewer than 15.
- **Public map servers** are for light use. Before releasing widely, set `MAP_TILE_URL`, `OVERPASS_URL` and `ROUTING_URL` to a paid or self-hosted service.

## Design decisions where the brief was open

- **Sabotage** hits a random unfinished objective, because Killers may not know where objectives are.
- **Digital activity** means rough circles shown to Killers 45 seconds late, created by finished objectives, items and abilities. Cloak stops them, Ghost blurs them, Decoy fakes them.
- **Killer objectives** are clue boxes that show one rough, minute-old area. The Tracker gets two.
- **The shop is a place.** Each match puts it on one random safe spot. Only Survivors see it, and they must stand within 5 m (plus up to 3 m) to buy. Bought items work anywhere. Change the distance with `shop_radius` in `game.config`.
- **Objective time:** solving the puzzle is not enough; 15 seconds (25 for hard) must pass in range. Accelerator, Engineer and Locksmith shorten that time.
- **Match end rewards** (25 coins for finishing, 50 for winning) are proposals.
- **Away for 3 minutes** counts as out, so a lost phone cannot stall a match.

## Not built

- Alerts when no match is running, such as party invitations. These need a push service (Firebase). During a match, urgent alerts do reach a locked phone.
- Languages other than English and Bulgarian. To add one, copy `app/lib/core/lang_bg.dart`.
- An admin page for reviewing suspicious movement, which is only logged.
