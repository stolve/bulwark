# BULWARK

A first-person co-op tower defense game for 1-4 players, built in **Godot 4.7**.
Defend the tower core in the middle of the arena against escalating waves of
attackers. Between waves you get a build phase: place defenses wherever you
like, and spend credits on team upgrades. Everything in the game — 3D models,
map, sound effects, and music — is generated procedurally (no external assets).

## How to play

**Got the zip?** Double-click `Play Bulwark.bat` — the engine is bundled, nothing to install.

**Cloned from GitHub?** Run `Setup.bat` once (downloads the Godot 4.7 engine,
~55 MB, and imports assets), then `Play Bulwark.bat`.

To sanity-check co-op on one PC, run **`Test Co-op (2 windows).bat`** — it opens
two windows, one hosting and one auto-joining.

### Real co-op (2-4 players)

1. One player clicks **Host Co-op Game**. Their local IP is shown in-game
   (allow the Windows Firewall prompt the first time).
2. Friends on the same network type that IP and click **Join Game at IP**.
3. Over the internet: the host must forward **UDP port 7777** on their router,
   or everyone can use a LAN-over-internet tool (Tailscale, ZeroTier, Radmin…)
   and join via that IP.

Players can join mid-game — they'll drop in at the tower.

## The loop

1. **Build phase (40s)** — place structures (keys 1-4), buy upgrades (TAB).
   Everyone presses **E** to start the wave early.
2. **Combat** — enemies pour in from the four orange gates and march at the
   tower. They'll smash through your barricades and turrets to get there, and
   swipe at players who get close. Fight with your bow alongside your defenses.
3. **Payout** — credits for every kill plus a wave-clear bonus (credits are a
   shared team pool). Then it's back to the build phase, one round at a time.
   The game ends when the tower core falls. Waves scale forever — see how far
   you can get.

## Controls

| Input | Action |
|---|---|
| WASD / Space / Shift | Move / jump / sprint |
| Hold LMB, release | Draw the bow, loose an arrow — longer draw = more damage and flatter flight |
| Hold RMB | Aim: zoom in, steadier mouse, perfectly straight arrows (hip fire has slight scatter) |
| 1-4 | Select structure (press again to put away) |
| LMB / R / Q | Place ghost / rotate / cancel |
| E | Ready up during build phase |
| TAB | Team upgrade shop |
| M | Mute / unmute audio (remembered between launches) |
| ESC | Pause menu / release mouse |

## Structures

| Key | Structure | Cost | Role |
|---|---|---|---|
| 1 | Palisade | $25 | Wooden wall — funnel or stall the horde |
| 2 | Spike Trap | $40 | Walk-over damage; enemies can't destroy it |
| 3 | Ballista | $75 (unlock $150) | Auto-fires bolts at the nearest enemy |
| 4 | Storm Totem | $110 (unlock $200) | Chain lightning zaps up to 3 enemies |

Ballista and Storm Totem start locked — buy their one-time unlock in the
TAB shop (shared by the whole team), then build as many as you can afford.

## Enemies

| Enemy | From wave | Threat |
|---|---|---|
| Grunt | 1 | The classic horde |
| Runner | 2 | Fast — gets to the tower before you're ready |
| Brute | 3 | Slow tank, smashes structures |
| Dragon | 4 | **Flies over your walls and traps** — shoot it down |
| Wizard | 6 | Stops at range and bombards the tower with magic — hunt them |
| Yeti Boss | every 5th | Massive HP, massive damage, announced with a roar |

HP scales up every wave, waves scale forever. You start with **0 credits** —
survive wave 1 with your bow alone, then build with what you earn.

## Credits

- Monster & character models: [Quaternius](https://quaternius.com) Ultimate Monsters pack — CC0 public domain (`assets/monsters/License.txt`)
- Bell tower: [Quaternius](https://quaternius.com) Medieval Village MegaKit — CC0 public domain (`assets/buildings/License.txt`)
- Mountain scenery: [Terrain3D](https://github.com/TokisanGames/Terrain3D) by TokisanGames — MIT license (`addons/terrain_3d/LICENSE.txt`)
- Sky HDRI (qwantani_puresky) and grass/rock textures (leafy_grass, rock_face): [Poly Haven](https://polyhaven.com) — CC0 public domain
- Everything else (code, map, sounds, music): generated for this project

## Tech notes

- Server-authoritative networking on Godot's high-level multiplayer (ENet).
  The host simulates enemies, waves, damage and economy; clients mirror state.
- Audio was synthesized by `tools/gen_audio.py` (pure Python, no deps) —
  rerun it if you want to tweak the sounds/music.
- Headless smoke tests: `engine\Godot_v4.7-stable_win64_console.exe --headless --path . -- --autotest`
  (solo game loop) and `-- --host-test` / `-- --join-test` (two-process co-op test).
