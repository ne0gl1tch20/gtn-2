# GTN2 — Product Direction

Decision date: 2026-12-03  
Status: Approved product direction  
Repository: https://github.com/ne0gl1tch20/gtn-2

## One-sentence product definition

GuessTheNumber 2 is a visually expressive incremental number-guessing game whose installed Flutter app is a lightweight trusted shell and whose game content is delivered as a signed, versioned package.

## Player promise

Make a guess, earn currency, buy something that makes the next guesses more rewarding, unlock automation, reach a milestone, prestige and visibly transform the game. The player should always understand what action advances them and why the next upgrade matters.

## First-launch experience

The first-run sequence is **Welcome to GTN2 → Choose/Create Profile → Download Resources confirmation → remaining setup → Play**. The selected profile and each completed setup step must persist independently so an interrupted setup resumes at the correct step. Returning players bypass onboarding.

The resource confirmation must explain the package size and network requirement before a download begins, show real progress/retry/cancel during transfer, verify the signed package before activation, and fall back to the bundled starter package when offline. The current UI implementation only presents the confirmation and bundled-starter fallback; the remote package downloader and remaining language/accessibility/audio setup screens are still pending.

## Core loop

1. Guess a hidden number inside a clear range.
2. Feedback explains whether the guess is too low, too high or correct.
3. A correct guess grants Money using a transparent formula, with readable streak and difficulty bonuses.
4. Money buys upgrades that change a concrete game variable: reward, range, streak value, automation rate or unlock threshold.
5. Automation becomes available as a progression reward; it supplements rather than erases the guessing identity.
6. Milestones unlock visual stages, new ranges and meaningful upgrade branches.
7. Prestige resets the short-term layer in exchange for a permanent multiplier or capability.
8. Ultra is a later optional meta-reset, only if it adds a distinct and understandable layer rather than another currency sink.

## Active systems

| System | Product role |
|---|---|
| Guessing / number range | Main interaction and identity |
| Money | Primary spendable resource |
| Upgrade catalog | Direct improvements to guess rewards and production |
| Streaks / difficulty | Skill and risk/reward modifiers |
| Automation | Unlockable idle progress tied to the number loop |
| Milestones | Clear short-, medium- and long-term goals |
| Prestige | First reset layer with forecast and permanent gain |
| Ultra | Optional late-game reset layer; must be separately justified |
| Statistics / achievements | Feedback and long-term records, not chores |
| Saves / settings / localization | Essential app infrastructure |
| Visual environments | Visualize progression, not RPG maps |

## Retire from the core product

Remove from active player-facing progression: trait builds and 320-trait collection, talent trees, relic inventory/equipment/sets, world boss combat, RPG quest/lore systems, Home Base as a stat-buff hub, Lucky Stake wagering, bot teams as a progression system, duplicate currency shops and menu routes that only exist to expose these mechanics.

Do not let retired systems continue granting hidden bonuses. Preserve legacy save fields only as migration/archive data until the migration window is closed. No destructive save reset.

## Design rules

- The main screen is the play space, not a launcher full of menus.
- The next meaningful purchase should be understandable without a wiki.
- Every upgrade shows current level, next effect, next cost and affordability.
- Automation displays its actual rate and effect on progression.
- Prestige previews exactly what resets, what persists and what is gained.
- Visuals react to earned milestones and purchases. Avoid static RPG inventory art.
- No artificial energy, mandatory daily chores, loot equipment or filler currencies.
- Compact navigation: Play, Upgrades, Prestige, Statistics and Settings.
- Support keyboard, touch, narrow phones, desktop windows and reduced motion.

## Current implementation status

The first implementation slice adds a new welcome screen, profile-first setup, persisted resource-confirmation state and a redesigned incremental play surface with compact Play / Upgrades / Prestige / Stats / Settings navigation. The old game engine and several legacy reward integrations are still underneath this new screen; this is a UI and onboarding foundation, not completion of the product reset.

## Acceptance checks

A new player understands the guess loop immediately, buys a meaningful upgrade early, sees the upgrade affect rewards, unlocks automation without losing manual play, understands prestige before confirming it and continues offline. Every visible system has a tested gameplay effect. Retired RPG mechanics do not appear in navigation or silently affect rewards.
