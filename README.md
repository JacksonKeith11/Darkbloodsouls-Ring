# Darkbloodsouls Ring

A Godot 4.7 soulslike boss-fight prototype: a knight against four bosses, the Mossbound Colossus (a stone
golem), the Fallen Hunter (a knight with your own tools), the Hollow Executioner (a headsman who feints) and the
Clockwork Knight (a brass automaton behind a tower shield).
It has trick weapons with two forms each in the style of Bloodborne, and rally: hit back quickly to
win back health you just lost. It also has rolling and backstepping with invincibility frames, lock-on,
stamina, chargeable heavy attacks, a healing flask, and a poise meter that drops the boss to one knee
so you can land a critical hit. It has a title screen, pause and settings menus, synthesised sound
effects, weapon trails and hit effects, and a whip that curls as it swings.

It also plays online: up to four players against any boss, one hosting and the others joining by IP address.

Working on it with Claude Code? See [CLAUDE.md](CLAUDE.md) for the workflow and the gotchas.

![Screenshots](docs/screenshots.png)

## Running it

**Windows:** download the zip from the [Releases](../../releases) page, unzip it and run
`DarkbloodsoulsRing.exe`. It's a single file with the game packed inside. Windows SmartScreen may warn that
it's from an unknown publisher (the build isn't code-signed): choose More info → Run anyway.

**Updates:** the title screen checks for a newer release. When there is one, "Update" downloads it (a few MB),
checks it and restarts the game on it; no new zip needed. (A release built on a new Godot engine asks for a
fresh download instead.) Turn it off in Settings → "Check for updates". In co-op, everyone needs the same version.

**From source (any platform):** open `project.godot` in Godot 4.7 (or newer 4.x) and press F5.

From the title screen choose **Fight**, pick a weapon, and the fight starts.

**Making a Windows build:** `export_presets.cfg` holds a "Windows Desktop" preset (x86-64, the game packed
into the exe, tests, tools and asset sources left out). In the editor use Project → Export, or run
`godot --headless --export-release "Windows Desktop" build/windows/DarkbloodsoulsRing.exe`. Godot needs its
4.7.2 export templates installed first (the editor offers to download them). `build/` is gitignored:
builds go on GitHub releases, not in git.

**Releasing:** on GitHub, Actions → **Release** → Run workflow, with a version such as `0.2.0`. It runs the
combat test, builds the Windows zip and publishes it as release `v0.2.0` (about 10 minutes). Locally,
`tools/build-release.sh 0.2.0` makes the same zip. See `docs/release.md`.

## Online co-op

From the title choose **Online co-op**:
- **Hosting:** enter a name and press **Host a room**. The lobby shows a four-letter room code; send it to your
  friends. It goes through a relay on jacksonfkeith.com, so nobody needs to set up their router.
- **Joining:** enter your name and the code, and press **Join with the code**.
- **Direct connection** (without the relay, lower latency): **Host directly** and friends **Join directly**
  with your IP address and port 24680. That works on the same network, or over the internet if you forward
  **UDP port 24680** or all use a VPN such as Tailscale. Windows asks to allow the game through the firewall
  the first time you host directly.
- **The lobby:** each player picks a weapon; the host picks the boss and the mode (Normal, Nightmare or Unhealing) and
  starts the fight. Everyone gets a
  cape colour (red, blue, green, gold) and a name tag over their knight.
- **In the fight:**
  - The boss has 75% more health for each extra knight.
  - It goes after the nearest knight, favouring whoever has been hurting it.
  - The Hollow Executioner marks one knight at a time for execution; the others break the mark by
    staggering it.
  - If you fall while a teammate fights on, you watch through their eyes. The fight is lost when everyone
    is down.
  - Only the host can start the next fight. Pausing doesn't stop the world.
- **Feel:**
  - Your own knight runs on your machine, so moving and dodging feel the same as offline, and whether
    you're hit is decided on your screen, with your i-frames.
  - Your hits on the boss count when they land on your screen.
  - The host's machine runs the boss.
  - Hit-stop is off online.
  - Expect teammates and the boss to look a little behind on a slow connection.

## Controls

| | Keyboard + mouse | Gamepad |
|---|---|---|
| Move | WASD | Left stick |
| Camera | Mouse | Right stick |
| Dodge / sprint | Space: tap to dodge, hold to sprint. Locked on, a dodge is a quickstep | B, the same way |
| Light attack | Left click | RB |
| Heavy attack | Shift + left click (hold to charge) | RT (hold to charge) |
| Transform weapon | Right click or F (mid-combo: transform attack) | LB |
| Shoot (parry) | E | LT |
| Weapon skill | C | Y |
| Drink from flask | R | X |
| Lock on | Middle click or Q | R3 |
| Switch target (locked on) | Mouse wheel | Flick the right stick |
| Pause | Esc | Start |
| Show hitboxes | F1 | Back |

## Menus and settings

- **Title screen:** the camera circles the arena. Its buttons are Fight, Settings, Controls and Quit.
- **Boss select:** Fight opens it. Pick the Mossbound Colossus, the Fallen Hunter, the Hollow Executioner or the
  Clockwork Knight, or the **Boss Rush** (W/S, the arrows, the D-pad or keys 1–5). Picking another boss reloads the arena with it. Under the cards,
  the **mode** switch picks how to fight:
  - **Normal:** the fight as it was made.
  - **Nightmare:** the boss wakes already in its second phase, with 35% more health, 30% harder blows and a quicker pace.
  - **Unhealing:** no flasks; rally is the only way to win health back.
  - **Boss Rush** runs all four in order, in the chosen mode. Your health comes back between bosses; your flasks don't.
    Offline only.
  Each card says which modes you've felled it in (saved).
- **Loadout:** pick one of seven weapons with W/S, the arrows, the D-pad or keys 1–7, and confirm with Enter, Space, a click or A.
  Retrying after a death or a win comes straight back here with your last pick and the same boss; Esc or B from
  there goes to the boss select, then the title.
- **Pause** (Esc / Start, or switching to another window): Resume, Settings, Controls, Restart fight, Quit to title, Quit game.
  It also works on the death and victory screens.
- **Settings:** mouse and stick sensitivity, invert Y, camera shake, master, effects and music volume (shown as percentages),
  fullscreen, and whether to check for updates. They're saved to `user://settings.cfg`.
- **In the fight:** a press that can't happen flashes the readout that says why: the blood bar for a skill you
  can't afford, the bullets line for an empty or holstered gun, the flask line when it's empty.
- **Controls:** the full key and button list, on the title and pause menus. It isn't shown during the fight.

Esc or B goes back a screen. The menus work with the mouse, keyboard or a gamepad.

## Sound and effects

- **Sounds:** every sound is synthesised by `tools/make_sounds.py`, 51 files across 34 sounds with variants.
  That covers swings (light, heavy, whip), stone impacts, footsteps for both characters, the golem's roar,
  grinding windups, slam boom and death, the Executioner's growl, chain rattle and armour clanks, rolls, the transform click, the flask, rally, the critical hit,
  the death and victory stings, and menu clicks. In-world sounds are positional.
- **Effects:**
  - Weapons leave a fading trail while they can hit.
  - Hits on the golem throw stone chips; hits on the Executioner's iron throw sparks; hits on the knight throw blood.
  - A critical hit adds a big spray and a flash of light.
- **The HUD:**
  - Under the bars, the quick items: the flask (a glowing amber flask, its count and a pip per charge) and the gun's
    quicksilver bullets (greyed out and marked "holstered" when the form puts the gun away). Each pulses when its
    count changes and flashes red when you press for something you haven't got.
  - A boss's name crosses the screen when it wakes.
  - A run of hits is added up by the end of the boss bar, and fades after a pause.
  - The screen's edge flashes red when you're hit and pulses red when you're low on health.
- **Secondary motion:**
  - The knight's cape hangs on spring bones. It billows behind a run, swings through rolls and stays out of
    the legs and back.
  - Locked on, the knight's head turns toward the target; the golem's head follows the knight while it's awake.
  - A hit nudges a boss away from the blow and blinks it warm. A heavy one (70+ damage or 30+ poise damage: heavies,
    finishers, a blow to the Clockwork Knight's key) shoves it harder and jolts it, its animation holding for a beat
    even mid-attack, and between its attacks it flinches away from the side it was struck on (not again for 4 s,
    so it can't be stunlocked; it never interrupts an attack). A flinch drops the Clockwork Knight's guard.
- **The whip** is a simulated chain of blades that trails behind and curls through each lash. Its hitbox
  stays a straight line along its full reach, so the curl is only visual.
- **Locked-on movement:** the knight strafes in eight directions (forward, the diagonals, sideways, backwards),
  crossfading between them, in one- and two-handed versions.
- **Blending:** each swing blends out of whatever came before (the last swing's recovery, a dodge, a run), and a
  swing that repeats the same motion crossfades into its twin, so combos flow instead of snapping.

## Music

Synthesised by `tools/make_music.py`, like the sounds: a slow minor theme for the menus, and a theme for each boss
that starts when it wakes. Each boss theme has a second layer that fades in with its phase two: the Colossus's
brass and great drums gain driving toms, a choir and string tremolo; the Hunter's racing strings gain a high
countermelody, snares and timpani; the Executioner's organ and tolling bell gain a choir, a faster bell and timpani
rolls. The music has its own volume in the settings.

## Trick weapons

Each weapon has a normal form and a trick form. Transforming from a standstill takes 0.5 s, and you can
still walk. Pressing transform during a combo, after the swing has landed, switches form *and* attacks
in one motion: the **transform attack**, which hits harder than either form's normal light. There's no
shield, so your defence is dodging and rally.

Every form has a full moveset, built the way the souls games build theirs:
- **A light chain** of three to five swings that builds to a **finisher**: a bigger swing with more damage and poise
  damage, and a longer recovery. Keep pressing and the chain starts again.
- **Two heavies:** a second heavy press during the first follows up with the other. Every heavy can be charged for up
  to +50% damage and poise damage by holding the button.
- **Attacks out of movement:** attack out of a roll or quickstep for a rising slash, out of a backstep for a lunging
  thrust, and while sprinting for a leaping slam.
- **Flow:** after a heavy, a transform attack or any of those, a light press carries on into the chain's second
  swing, so you can weave them together: roll, rising slash, then into the chain; or heavy, heavy, then light.
- **Hyper armour:** heavies, two-handed finishers, leaps and every greatsword swing shrug off hits that would only
  flinch you, while they wind up and swing. You still take the damage, and a knockdown still interrupts.
- **Aiming:** each swing turns to your lock or soft-lock target as it starts; without one, the stick can still steer
  it during the windup.

| Weapon | Normal form | Trick form |
|---|---|---|
| Saw Cleaver | Four quick slashes (32–34) ending in an overhead chop (46). Heavies 72 and 66. Best rally (×1.3) | Two-handed extended saw, 1.5 m reach: sweep, slash, armoured overhead (46, 50, 64). Heavies 98 and 90 |
| Holy Moonsword | Thrust, slash, thrust, overhead (38–52), long lunges; a backstep thrust that lunges 6 m/s. Heavies 80 and 74 | Sheathed greatsword, armoured throughout: slash, sweep, overhead (62, 66, 84). Heavies 125 and 115. Breaks poise fastest |
| Threaded Cane | Five fast thrusts and flicks (28–30, finisher 38) for 10 stamina each. Low poise damage | Whip, about 3 m reach: two lashes and a spin (34, 34, 42). Heavies: a spin, then another |
| Hunter Axe | Two hard chops and an overhead (42, 46, 58). Heavies 86 and 80 | Two-handed poleaxe: sweep, slash, armoured overhead (56, 58, 72). Heavies: two armoured spins (100, 90) |
| Bellbreaker | A broad longsword: four slashes ending overhead (40–56). Heavies 84 and 78 | The blade slots into a bronze bell: a slow two-handed hammer, armoured throughout (78, 74, 96). Heavies 140 and 128: the most poise damage of any weapon |
| Reaper's Crook | A hooked sickle: five quick cuts (28–30, finisher 40). The best rally (×1.4) | Unfolds into a scythe with 2.0 m reach: two sweeps, a slash and a spinning finisher (52–64). Heavies 96 and 88 |
| Twin Fangs | A long curved dagger: five of the fastest swings in the game (22–24, finisher 32), short reach | Splits in two, a blade in each hand (the gun goes away): cross-cuts and a rending finisher (22–40) |

All the numbers are in `scripts/weapon_data.gd`.

## The gun and parries

The knight carries a flintlock pistol in the left hand, with 20 bullets per fight. A shot hits for 12
wherever you aim: at your lock target, at an enemy roughly ahead, or straight ahead.

**Parrying:**
- **When:** shoot the golem in the moment before its **sweep**, **backhand** or **charge** lands (from within
  9 m), and it's knocked to its knees, exactly like a poise break.
- **The payoff:** walk in and press attack for the 280-damage critical hit.
- **What can't be parried:** shooting too early does nothing special, and the slams, stomp and burst can't
  be parried at all.

**The tell:** while an attack can be parried, the golem's core, joints and crystals flare, the Hunter's
visor goes white-hot, and the Executioner's eyes and axe edge blaze. Shoot while it's glowing.

**The Fallen Hunter** can be parried too: shoot it in an attack's windup or while it drinks. It carries a gun as
well: its shot in *your* attack's windup, from within 9 m, staggers you for 0.9 s.

**The Hollow Executioner** can be parried in its overhead, sweep and feint, but its feint flares only before
the real swing: a shot at the raise does nothing.

**Two-handed forms:** as in Bloodborne, they put the gun away (the HUD says "Gun holstered"), so shooting
is part of the trade-off when you transform.

## Weapon skills and blood

The dark red bar under stamina is **blood**. It fills as you land hits (a quarter of the damage you
deal, plus 30 for a critical hit). Each weapon form has a skill (C / Y) that spends it, and a tick on
the bar marks the current skill's cost.

| Form | Skill | Blood | What it does |
|---|---|---|---|
| Saw Cleaver | Serrated Flurry | 35 | Three rapid cuts (22 each) |
| Saw Cleaver (extended) | Saw Grind | 50 | Grinds the saw through the target, five hits of 20 |
| Holy Moonsword | Moonlight Thrust | 40 | A long lunging stab for 95 |
| Holy Moonsword (sheathed) | Moonlight Wave | 60 | A heavy swing (70) that launches a crescent of moonlight 16 m (90) |
| Threaded Cane | Needle Flurry | 35 | Four quick stabs (18 each) |
| Threaded Cane (whip) | Whip Crack | 45 | A lash with 35% more reach and 45 poise damage |
| Hunter Axe | Hunter's Rally | 50 | A war cry: +30% damage and poise damage, +50% rally, for 15 s |
| Hunter Axe (poleaxe) | Whirlwind | 55 | A spin that hits three times (45 each) |
| Bellbreaker | Tolling Edge | 45 | Rings the blade: +20% damage and +60% poise damage for 12 s |
| Bellbreaker (hammer) | Great Toll | 60 | An armoured smash (90) that sends a shockwave rolling 9 m (80, 60 poise) |
| Reaper's Crook | Bloodletting | 35 | Three rapid hooks (22 each) |
| Reaper's Crook (scythe) | Harvest | 55 | A spin that reaps four times (40 each) |
| Twin Fangs | Viper Flurry | 35 | Five lightning stabs (16 each) |
| Twin Fangs (split) | Twin Tempest | 40 | Four cross-cuts with both blades (20 each) |

**Targeting:**
- **Soft-lock:** when you're not locked on, attacks turn toward an enemy within 6 m and about 60° of where
  you're pushing or facing, and shots toward one within 22 m and 35°.
- **Switching targets:** while locked on, the mouse wheel or a right-stick flick moves the lock to the next
  enemy on screen.

## Rally

When you take a hit, the health you lost stays on the bar in **orange**. It stays fully recoverable for
1 s, then drains away at 12 HP per second. Every hit you land wins some of it back: 40% of the damage
you deal, times the weapon form's rally multiplier. A critical hit counts with its full 280 damage.
Taking another hit replaces whatever orange was left with the new loss.

## The arena

A moonlit plaza:
- **The floor:** a shader draws its flagstones in rings round a bronze crescent medallion, with bronze
  inlay rings and spokes.
- **The edge:** three steps rise to a colonnade of 16 fluted columns carrying curved lintels. Two columns
  have fallen, and their pieces lie as rubble. A parapet runs round the outside.
- **Lighting and atmosphere:**
  - Eight bronze braziers between the columns give flickering firelight and embers.
  - Cool moonlight falls across the plaza.
  - Gothic spires stand as silhouettes in the haze, and ash drifts through the air.
  - The image is finished with low ground mist, light volumetric fog, AgX tonemapping and a gentle grade.

The architecture comes from `assets/arena/source/build_arena.py`, the floor from `shaders/floor.gdshader`,
and `scripts/arena.gd` lays it all out.

## How it plays

- **Dodging works like Bloodborne's:**
  - **Locked on:** a dodge is a **quickstep**, a fast, low 2.7 m dash in the direction you're pushing,
    still facing your target. It takes 0.36 s, you're invincible from 0.02 s to 0.2 s, it can chain into
    another dodge or an attack from 0.26 s, and it costs 13 stamina. It leaves a faint grey mist.
  - **Locked on with no direction held:** a quickstep backwards.
  - **Locked on, pushing straight at the target** (within 30°): a roll.
  - **Not locked on:** a roll, or the backstep with no direction held.
  - Turn off `quickstep_when_locked` on the Player node to roll everywhere.
- **Roll:** a snappy roll (0.56 s). You're invincible from 0.03 s to 0.33 s. The roll's recovery can be
  cancelled into another roll or an attack from 0.44 s. It costs 16 stamina. Rolls trigger when you release
  the button, so the same button can sprint while held.
- **Backstep** (not locked on): tapping dodge with no direction held hops 1.8 m back. You're invincible until 0.2 s. It costs 10 stamina.
- **Input buffer:** a roll, attack, transform or drink pressed up to 0.3 s early still comes out. During a swing,
  pressing attack again (or heavy, transform, skill, shoot) queues it however early you press.
- **Combos have a rhythm:** the next swing starts 40% of the way into the current one's recovery, so a cleaver
  chain runs about two swings a second and a greatsword chain about one and a quarter. A roll still cancels a
  swing 0.08 s after it passes. Each swing plants the feet in its windup and steps in as the blade comes round.
- **Hits have weight:** a landed blow freezes the action for a beat (0.06 s, 0.1 s for heavy and two-handed
  hits) and nudges the camera. Offline only.
- **Stamina:** 100. It refills at 50 per second after a 0.6 s pause, or a longer one if you run it dry. With an
  empty bar you can't roll or attack.
- **Flask:** 4 charges, 45 HP each. The drink takes 1.1 s and the heal lands at 0.53 s. You can only shuffle while drinking.
- **Lock-on:** picks the target nearest the centre of the screen. The camera frames you in front with the boss beyond,
  and you strafe. Pressing lock-on with nothing to target recentres the camera behind you.
- **Getting hit:** staggers you. The slam's fists knock you down, and you can't be hit while you're on the ground.
  Each attack lands at most once, even when two of its hitboxes overlap you.

### The Colossus (1300 HP)

| Attack | When | Tells | Live frames (30 fps) | Damage |
|---|---|---|---|---|
| Slam | up to 5.2 m, in front | Long overhead windup. It stops turning at frame 30 | Fists 44–50, shockwave 46–50 | 42 (knockdown) / 24 |
| Delayed slam | the same, more often when you've been rolling a lot | The slam's windup freezes at the top for 0.8 s, still tracking you | Same as the slam | Same |
| Sweep | up to 4.2 m, in front | Torso coils to its right. It stops turning at frame 26 | Right hand and forearm 33–44 | 34 |
| Backhand | follows a sweep (30% of the time, 65% in phase two) | The left arm coils the other way | Left hand and forearm 33–44 | 34 |
| Stomp | within 3.6 m, any side; almost certain if you linger at its side or back | Lifts its right foot high | A 3.4 m shockwave all round, 22–26 | 30 (knockdown) |
| Charge | 6.5–17 m, in front | Drops its shoulder and roars | Its body, 20–46, running about 9 m in a straight line | 38 (knockdown) |
| Core Burst (phase two) | within 5 m, any side | Hunches over its core, which swells and glows for 1.4 s | A 4.6 m explosion all round, 42–46 | 44 (knockdown) |

After the slam it stays bent over for about 0.7 s, which is the window to punish it.

**How it thinks:**
- Every 0.2 s it picks from the attacks that fit your distance and angle. Each attack has a cooldown, and
  it rarely uses the same one three times running.
- It reads what you're doing:
  - **Lingering at its side or back** brings the stomp.
  - **Rolling a lot** brings the delayed slam.
  - **Drinking from the flask** makes it much likelier to punish.
  - **Staying out of reach** brings a charge, or it walks you down.
- **Crowding its front** makes it back off a step. It turns faster when you're behind it.

**Phase two** starts at half health. It roars (a shockwave that knocks you down and clears you off it),
and its core and joints burn hotter and throb. From then on it:
- swings 15% faster and walks 35% faster;
- recovers 40% faster between attacks;
- chains the sweep into the backhand more often, and the backhand into a slam;
- adds the Core Burst.

After the slam it stays bent over for about 0.7 s, which is the window to punish it. It doesn't flinch from single hits, but it has a hidden **poise** meter of 120, and each hit takes the move's poise damage.
The meter refills after 5 s without being hit. When it empties, the golem drops to one knee for about 4 s.
Walk up to its front and press light attack between frames 16 and 100 of the kneel to drive your weapon
into its core: a 280-damage **critical hit**, one per stagger. The head takes 1.25× damage.

### The Fallen Hunter (760 HP)

A knight who came before you, in blackened armour with a red glow behind the visor. It's your own knight, driven
by an AI instead of the controls, so it has your moves and timings. It quicksteps with i-frames, chains combos,
charges heavies and transform-attacks with the Saw Cleaver. It also shoots, drinks and uses its weapon skill when
its blood allows.
- **Its hits** are scaled to 55% (a light about 18), since every one staggers you.
- **How it fights:**
  - It circles you at about 3.6 m, closes in or rolls in from range, and shoots or switches to the long
    saw from mid-range.
  - It punishes openings: you drinking, staggered, recovering from a swing or a shot.
  - It answers your swings: often with a quickstep aside, sometimes with a gun parry if your windup is long
    enough.
  - Below 35% health it backs off and drinks: 2 flasks, 18% of its health each. Shoot it mid-drink.
- **Hitting it:** light hits make it flinch, but a third flinching hit within 1.4 s doesn't: it shrugs it off
  and quicksteps away, so it can't be stunlocked. It doesn't flinch during its heavies and skills.
- **Poise** is 100, and it refills after 3 s without a hit. When it runs out, or when it's parried, the Hunter
  drops to one knee for about 2.5 s. The critical hit (280) can start from 0.3 s to 2.0 s into the kneel.
- **Phase two** starts at half health. It roars into a frenzy, untouchable while it roars. For the rest of the
  fight it hits 25% harder, does 20% more poise damage, decides faster, dodges and parries more often, and its
  combos run one swing longer.

### The Hollow Executioner (1150 HP)

A towering headsman in an iron cage hood, with a crescent axe. It's slow to turn (2.3 rad/s) and walks at
2.4 m/s, but its axe reaches 4.4 m. Its iron armour throws sparks. The head takes 1.25× damage.

| Attack | When | Tells | Live frames (30 fps) | Damage |
|---|---|---|---|---|
| Overhead | up to 4.4 m, in front | Raises the axe; stops turning at frame 32. Parry 26–38. May chain into a sweep | Blade 41–47, shockwave 44–47 | 46 (knockdown) / 22 |
| Delayed overhead | the same, more often when you've been rolling | Freezes at the top for 0.75 s. Parry 33.5–39, after the hold | Same | Same |
| Feint | up to 4.2 m | The overhead's raise and pause (no tell), then the axe whips round sideways. Parry 44–50. More often after you've shot at it | Blade 50–58 | 46 (knockdown) |
| Sweep | up to 4.4 m, 60° either side | A long sideways wind-up. Parry 22–32. May chain into an overhead | Blade 33–43 | 46 (knockdown) / 30 (haft) |
| Kick | up to 2.3 m, much more often under 2 m | A quick lift of the knee | Foot 12–17 | 24 (knockdown) |
| Chain spin (phase two) | up to 8 m | Throws the axe out on a chain and whirls it round itself, widening from 2.2 m to 8 m | 22–108 | 40 (knockdown) |

- **Poise** is 110. A break drops it to one knee, leaning on its axe, open to the 280 critical hit.
- **Phase two** (at half health) adds the chain spin and makes it faster. Roll through the axe as it comes round,
  or stay beyond 8 m.
- **The mark** (co-op only): every 16 s it marks its target for execution. That knight takes 1.5× damage from it
  and it hunts nobody else, for 12 s or until it's staggered: a parry or a poise break by anyone ends the mark.
  The marked knight sees "Marked for execution" and a red ring over their head; teammates see it by their name.

### The Clockwork Knight (1250 HP)

A brass automaton knight, 2.9 m tall, with a clock dial on its chest, a tower shield and a long sword. A winding
key turns in its back.

- **The shield:** between attacks (and through its thrust, bash and charge) blows from in front are blocked: 15% of
  the damage and no poise damage. An unarmoured swing that meets the shield **rebounds**, a short stagger. Bait its
  swings, hit it during the others, or go round it.
- **The key:** it winds tighter as the fight goes on, and the tighter it's wound, the faster it moves (up to 30%
  faster after 45 s). Striking the key in its back does 1.5× damage and 2.5× poise damage, and a poise break
  unwinds it. It doesn't like you behind it: expect a spin or a bash.

| Attack | When | Tells | Live frames (30 fps) | Damage |
|---|---|---|---|---|
| Thrust | up to 4.6 m, in front | Draws back behind the shield, then lunges. Parry 10–19. May chain into a sweep | 22–30 | 40 |
| Sweep | up to 3.8 m, 60° either side | Cocks the sword back to the right. Parry 14–23. May chain into a thrust | 26–34 | 40 |
| Shield bash | up to 2.8 m | Loads the shield back | 13–18 | 30 (knockdown) |
| Three cuts | up to 4.4 m | High-right, backhand, overhead; each can hit. Parry the third, 44–52 | 11–16, 31–36, 55–61 | 40 each |
| Charge | 6–16 m | Crouches behind the shield with the sword levelled. Parry 8–18 | 20–52 | 36 (knockdown) |
| Steam burst (phase two) | up to 5 m, all round | Gathers in, the dial swelling | 42–46 | 40 (knockdown) |
| Spin (phase two) | up to 4.2 m, all round | Two full turns with the sword held out | 20–80 | 40 |

- **Poise** is 130, and a break drops it to one knee, open to the 280 critical hit.
- **Phase two** (at half health) **overclocks** it: it vents steam, winds to the limit for good, and adds the steam
  burst and the spin.

## Tuning

Almost everything is an exported variable. Select the Player or Golem node in `scenes/main.tscn` (or the root
of `scenes/hunter.tscn`) and change values in the Inspector: roll and backstep timings, i-frames, stamina costs, rally hold, drain and
ratio, transform timing, flask charges, poise, critical damage and speeds. Every weapon form's moves
(timings, damage, poise damage, lunge, stamina, charge), reach, hitbox size and rally multiplier live in
`scripts/weapon_data.gd`. The golem's attacks, frame windows, hitbox sizes and damage are in the tables at
the top of `scripts/golem.gd`.

The knight's animations follow the state machine. Each move maps its timings onto its animation (marks in
`WeaponData.ANIM_MARKS`), so the same animation can play faster for the cane and slower for the greatsword.

Press F1 in game to see hurtboxes (blue) and live hitboxes (red).

## Layout

```
scenes/main.tscn        arena, lighting, player, golem, camera, HUD
scenes/player.tscn      the knight: model, body collider, hurtbox
scenes/golem.tscn       the golem model and its body collider
scenes/hunter.tscn      the Fallen Hunter: the knight on the enemy layers, hitting the player's hurtbox
scenes/executioner.tscn the Hollow Executioner's model and body collider
scenes/clockwork.tscn   the Clockwork Knight's model and body collider
scripts/player.gd       movement, roll/backstep/sprint, stamina, weapons and transforms, rally, flask, critical, lock-on, hit reactions
scripts/weapon_data.gd  the seven trick weapons: both forms' movesets, reach, hitboxes, rally, skills
scripts/golem.gd        AI, attacks, poise and stagger, bone-attached hit/hurtboxes, death
scripts/hunter.gd       the Fallen Hunter: player.gd driven by an AI, with a boss's flinches, poise, kneel and frenzy
scripts/executioner.gd  the Hollow Executioner: golem.gd with its own moves, the feint, the chain spin and the mark
scripts/clockwork.gd    the Clockwork Knight: golem.gd with its own moves, the shield, the winding key and the overclock
scripts/boss_data.gd    the bosses on the boss select screen and their scenes
scripts/net.gd          online sessions: hosting, joining, the lobby's roster, starting a fight together (autoload "Net")
scripts/knight_net.gd   a knight's link online: snapshots and moves to the other machines, replicas replaying them
scripts/boss_net.gd     the boss's link online: the host's events and snapshots out, clients' hits in
scripts/hitbox.gd       damaging volume: on for active frames, one hit per target, checks in-between positions on fast swings
scripts/hurtbox.gd      hittable volume that forwards hits to its owner's take_hit()
scripts/camera_rig.gd   orbit and lock-on camera with a spring arm
scripts/hud.gd          bars (rally in orange), quick items, weapon, boss bar, reticle, banners
scripts/item_slot.gd    a quick-item slot (the flask, the bullets), drawn in code
scripts/menus.gd        title, boss select, loadout, online, lobby, pause, settings and controls screens
scripts/main.gd         spawns the chosen boss; runs title → boss select → loadout → fight, pause and retries
scripts/sfx.gd          plays sound effects, positional or flat, on the SFX bus (autoload "Sfx")
scripts/fx.gd           hit bursts, the critical flash, quickstep mist, muzzle flash, bullet tracers
scripts/projectile.gd   a travelling hitbox (the Moonlight Wave)
scripts/arena.gd        lays out the arena: floor, steps, colonnade, braziers, spires, ash, invisible wall
shaders/floor.gdshader  the plaza floor
scripts/weapon_trail.gd the ribbon behind a swinging weapon
scripts/whip_rope.gd    the whip's simulated chain
scripts/inputs.gd       every input binding, registered in code
scripts/game.gd         settings (saved), hit-stop, camera shake, debug boxes, the chosen weapon and boss (autoload)
scripts/model_util.gd   switches on the vertex colours the Blender models use
scripts/ui_style.gd     the look the HUD and menus share (the serif title font)
scripts/debug_shapes.gd the see-through hit/hurtbox meshes shown with F1
assets/knight/          knight.glb and the Blender script that builds, rigs and animates it
assets/weapons/         weapons.glb (all fourteen forms, the off-hand dagger and the pistol) and its Blender script
assets/golem/           golem.glb and its Blender script (plus render.py for previews)
assets/executioner/     executioner.glb and its Blender script
assets/clockwork/       clockwork.glb and its Blender script
assets/arena/           arena.glb (steps, columns, lintels, parapet, braziers, spires, rubble) and its Blender script
assets/sfx/             the generated sound effects
tools/make_sounds.py    synthesises assets/sfx (standard-library Python)
tools/make_music.py     synthesises assets/music: the title theme and each boss's two stems
scripts/music.gd        plays the music: crossfades, the phase-two layer (autoload "Music")
assets/music/           the generated music
tools/net-test.sh       runs the online checks: a real host and clients on this machine (direct, or through a relay), every round at once
tools/check.sh          every check before a push: the combat test, then the online checks
tools/update-test.sh    the in-game updater end to end: two packs, a local server, a real update and restart
scripts/updater.gd      in-game updates: checks the latest release, downloads the pack, restarts on it (autoload "Updater")
tools/build-release.sh  builds the Windows release zip (test, export, check, zip); tools/fetch-templates.py gets the export templates
.github/workflows/      release.yml: builds and publishes a GitHub release (Actions → Release → Run workflow)
scripts/relay_peer.gd   the relay transport: Godot's multiplayer over a WebSocket to the relay on the website
tests/                  headless combat test and screenshot scripts
docs/                   one doc per area (how it works, directives, gotchas), for working on the code
```

Physics layers: 1 world, 2 player body, 3 enemy body, 4 player hurtbox, 5 enemy hurtbox.

## Checks

```
godot --headless --fixed-fps 60 res://tests/combat_test.tscn
```

The test runs 241 checks in about 25 seconds (`tools/check.sh` runs it and then the online checks, about 45 seconds) (add `-- hunter`, `-- executioner`, `-- clockwork` or `-- modes` to run only those, in about a minute):
- **Dodging:** well-timed and early rolls, the backstep, and the quickstep (direction, distance, length,
  back when neutral, forward still rolling, the two-handed version, dodging the slam, and the golem counting it).
- **Movesets:** the cleaver's chain running to its finisher, the heavy follow-up, a light after a heavy carrying on
  from the chain's second swing, the roll, backstep and sprint attacks, hyper armour (a greatsword swing through a
  flinch but not a knockdown; none on a cleaver light), every move replicating by key, and every swing of every
  moveset landing from 2 m.
- **Dual wielding:** the split Twin Fangs show the off-hand blade, put the gun away and cross-cut; joined again,
  the gun comes back.
- **Weapons:** every weapon form's light attack landing, transforming both ways (the form, the model, the two-handed stance),
  transform attacks, the whip out-reaching the cane, heavy and charged heavy damage.
- **Rally:** gaining it, winning it back, draining, being replaced.
- **Gun:** bullets, two-handed forms and an empty gun stopping it, parrying the sweep into a critical hit,
  early shots and the slam not parrying.
- **Skills:** blood filling and gating skills, every form's skill and its cost, multi-hit counts, the
  Moonlight Wave from 10 m, the buff, and the whip's stretched reach.
- **Feedback:** refused presses reporting what's missing (blood, a holstered gun, an empty flask), and the weapon
  hitbox's sweep step and debug box matching every form.
- **Targeting:** soft-lock turning an attack, and switching between two locked targets.
- **Updater:** version comparison, which manifests it trusts, which downloaded pack it starts on (and skipping one
  that never confirmed), the checksum, and staying off in development. `tools/update-test.sh` runs a real update
  end to end against a local server (about 20 seconds).
- **Hit reactions:** a light blow shoving the golem, a heavy one flinching it the right way and not again within the
  cooldown, a heavy one mid-attack only jolting it, and the Clockwork Knight flinching with its guard down from a key
  strike but not from a blocked one.
- **Golem:** each of its moves landing where it should (the stomp behind it, the charge from 9 m, the delayed slam
  catching a roll timed for the normal one, the burst all round), its choices (charging from range,
  stomping loiterers, more delayed slams against rollers, no burst in phase one), combos, backing off, the
  phase-two roar, and a 60-second free fight to check it keeps mixing its moves and never gets stuck.
- **Feedback:** the golem's and the Hunter's parry tells, the boss's title card, the run-of-hits count and its fade,
  the low-health vignette, and felled bosses being marked.
- **Polish:** every sound loads, the weapon trail, the whip's curl, strafing (eight directions) and walking backwards,
  a repeated swing crossfading through its twin clip, the music (seven looping stems, the theme on waking, its layer
  in phase two, the fade at the end), the cape
  swinging, and both heads turning to their target.
- **Fallen Hunter:**
  - It replaces the golem when chosen, and the boss bar names it.
  - Flinches, and the third quick hit making it slip away.
  - A poise break into a kneel and a critical hit, and getting back up.
  - Parries both ways: your shot in its windup, its drink as a parry window, its shot staggering you.
  - Its swing and shot landing, scaled.
  - A free fight where it attacks and dodges.
  - Drinking when low, the frenzy at half health, and its death ending the fight.
- **Hollow Executioner:**
  - It replaces the golem when chosen, with its boxes and metal hits, and a sword reaches it from 1.8 and 2.2 m.
  - The overhead's tell and landing, and parrying it; the feint showing no tell (and ignoring a shot) during
    its raise, parrying its real swing, and its sweep landing; feinting more after being shot at.
  - The sweep, the kick's knockdown, the chain spin catching a knight at 6.5 m and missing one at 10.5 m.
  - The mark with two knights: the extra damage, the HUD line, and a poise break ending it; its death.
- **Clockwork Knight:** its boxes and the key, the shield blocking a front blow (a fraction, no poise) and the key's
  1.5× damage and 2.5× poise, a swing rebounding off the shield but landing from behind, each move landing (thrust,
  sweep, bash and its knockdown, the three cuts hitting more than once, the charge), the thrust's tell and parry,
  winding faster and unwinding on a poise break, phase two's burst and spin, and its death.
- **Modes:** Nightmare's health, damage and immediate phase two (golem) and harder hits (Hunter), Unhealing's empty
  flask, the boss select's rush card and mode switch, and the boss rush running every boss in order with health
  restored and flasks carried, then marking the rush felled.
- **Menus:** settings saving to disk, title → boss select → loadout → fight, back between them, pause, back and
  resume, the pause menu after the fight ends, back from a post-fight loadout going to the boss select and then the
  title, and only the first ending getting a banner.
- **Everything else:** the flask, stamina rules, the golem's poise break and the critical hit, lock-on, one hit per attack,
  and death (which also clears the buff readout).

`tools/net-test.sh` runs the online checks: a real host and client on this machine, over localhost, for each boss,
then three knights, every round at once (about 20 seconds); `--relay` runs them through a relay instead (see `docs/online.md`). They cover joining, loading in together, knights and moves replicating, hits judged on the
right machine in both directions, a boss's flinch, a poise break and a critical hit across the network, the Executioner's mark, the boss's death, and leaving.

The exit code is the number of failures. After adding a script with a new `class_name`, run
`godot --headless --import` once first.

`res://tests/hunter_shots.tscn -- <folder>` renders the boss select and the Fallen Hunter (title card, a swing, the
parry tell, the kneel, the frenzy, a fight, low health), `res://tests/golem_shots.tscn -- <folder>` the golem's
moves, its parry tell and phase two, `res://tests/executioner_shots.tscn -- <folder>` the Executioner's
moves, the chain spin, the mark and its death, and
`res://tests/arena_shots.tscn -- <folder>` the arena from four angles.
`res://tests/shots.tscn -- <folder>` renders the menus, a weapon trail with hit sparks, the whip mid-lash,
strafing, the critical hit and the pause menu. It needs a display, not `--headless` (see CLAUDE.md).

## Rebuilding the models

Everything is generated in Blender. The scripts cover the meshes, the rigs and every animation:

```
blender -b -P assets/knight/source/build_knight.py -- /tmp/knight && cp /tmp/knight/knight.glb assets/knight/
blender -b -P assets/weapons/source/build_weapons.py -- /tmp/weapons && cp /tmp/weapons/weapons.glb assets/weapons/
blender -b -P assets/golem/source/build_golem.py -- /tmp/golem && cp /tmp/golem/golem.glb assets/golem/
blender -b -P assets/executioner/source/build_executioner.py -- /tmp/executioner && cp /tmp/executioner/executioner.glb assets/executioner/
blender -b -P assets/clockwork/source/build_clockwork.py -- /tmp/clockwork && cp /tmp/clockwork/clockwork.glb assets/clockwork/
blender -b -P assets/arena/source/build_arena.py -- /tmp/arena && cp /tmp/arena/arena.glb assets/arena/
```

Weapons are built in grip space (grip at the origin, weapon along +Z) and hang on the knight's `sword`
bone. To see one in the knight's hand, build the knight with `PREVIEW_WEAPON=poleaxe` and render frames with
`ARM=KnightRig CAMSCALE=0.5 blender -b /tmp/knight/knight.blend -P assets/golem/source/render.py -- out three Spin:12`.
If you change an animation's timing, update its marks in `WeaponData.ANIM_MARKS` (or the `_sync` calls in
`player.gd`, or the frame windows in `golem.gd`).

## Not done yet

- No key rebinding, and no checkpoint or fog gate.
- Strafing has no diagonal blend: it picks the closest of forward, back, left and right.
