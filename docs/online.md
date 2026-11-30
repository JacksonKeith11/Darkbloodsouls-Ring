# Online co-op

`scripts/net.gd` (autoload `Net`: sessions, the lobby's roster, starting a fight),
`scripts/knight_net.gd` (class `KnightNet`), `scripts/boss_net.gd` (class `BossNet`), the online parts
of `scripts/main.gd`, `scripts/player.gd`, `scripts/golem.gd` and `scripts/hunter.gd`, the online and
lobby screens in `scripts/menus.gd`, and `tests/net_test.gd` with `tools/net-test.sh`.

## How it works

- **Transport:** Godot's high-level multiplayer over ENet (UDP), up to four knights, port 24680.
  - The host is peer 1. Others join by IP address: on a LAN, or over the internet if the host forwards
    UDP 24680 or everyone uses a VPN such as Tailscale.
  - There's no relay or host migration: if the host leaves, the session ends for everyone.
- **The lobby:**
  - `Net.roster` maps each peer id to its name, weapon index and slot. The host owns it and sends it to
    everyone (`_set_roster`), together with the boss it has picked.
  - Slots decide each knight's start position (`main.SLOT_POSITIONS`) and cape colour
    (`Net.SLOT_COLOURS`). A peer that joins once the fight has started, or into a full session, is turned
    away with a reason.
- **Starting a fight:**
  - `Net.start_fight()` (host) makes every peer load the arena through `Net.load_fight`, which reloads
    the scene.
  - `main.gd` builds a knight per roster entry: its own is the scene's Player, renamed `Knight_<id>`;
    the others are instanced from `player.tscn`.
  - Each knight gets a `KnightNet`, and the boss gets a `BossNet` (plus a `KnightNet` if it's the
    Hunter). The peer then reports loaded.
  - When the last peer has, the host sends go (`all_loaded`), `Net.live` turns on, and the fight begins.
    Retrying is the host starting a fight again.
- **Who decides what:**
  - **A knight's owner runs it:** input, movement, the state machine. Everyone else has a replica
    (`net_puppet`).
  - **Replicas re-run the same code.** The owner sends every move as it starts (`action_started`:
    attack with its move key and form, roll, quickstep, backstep, shoot, transform, drink, critical,
    stagger, hurt, die). The replica replays it (`apply_action`), so animations, hitboxes, sounds and
    effects match.
  - **Snapshots** at 30 Hz carry position, velocity, facing, the stick, held buttons, state, health,
    weapon, form, bullets, flasks and lock target. A replica eases toward them and snaps beyond 2.5 m
    (`_net_correct`).
  - **Hits on a knight are judged by its owner:** a replica's `take_hit()` returns false. The golem's or
    Hunter's blows land on whichever machine's knight they reach, using that machine's copy of the boss,
    so i-frames are exact for the player dodging.
  - **Hits on the boss are judged by the attacker:** your knight's blade lands on your copy of the boss,
    which shows the hit and forwards it to the host (`BossNet.forward_hit`), whose boss applies it. Other
    players' replicas never deal damage (`target_mask` 0); the Hunter's replica keeps mask 8, so its
    blows land on your knight.
  - **The host decides parries and critical hits:** gunshots (`forward_shot`) and a critical hit's
    begin, damage and end (`forward_critical`). It broadcasts the critical-hit hold to the other
    replicas.
  - **The boss's AI runs only on the host.**
    - The golem's replicas start attacks when told (`attack_started`). Between attacks they play the
      walk or idle in the 20 Hz snapshot and follow its position.
    - The Hunter is a knight, so it travels by `KnightNet` like a player. Its kneel replays through
      `_break_poise` and its frenzy as an attack with the move key `frenzy`.
    - Waking, phase two and death go through `BossNet` for both bosses.
- **Online differences:**
  - Hit-stop is off (`Game.hit_stop`), because it slows the engine clock and every machine must keep the
    same one.
  - Pausing opens the menu without stopping the world, and your knight stands still while it's open.
  - Only the host can restart (for everyone). Quitting to the title leaves the session.
- **The party:** boss health scales with the roster size.
  - A knight that falls watches a teammate ("You have fallen. Watching ...").
  - The fight is lost when every knight is down.
  - Teammates have name tags (seen through walls) and small health bars under your HUD.
  - A player who leaves mid-fight is removed, and the boss rescales and retargets.

## Testing

`tools/net-test.sh [golem|hunter]` runs a real host and client on this machine (both rounds with no
argument, about two minutes). Run it before pushing any change to the online code. It covers:
- joining and the roster;
- loading in together;
- replicas of each knight and the boss;
- movement and a move replicating;
- client hits reaching the host's golem and Hunter, and the health coming back;
- the golem's slam and the Hunter's blows judged on the client;
- a poise break replicated and the client's critical hit;
- the boss's death ending the fight on both;
- leaving.

It runs in real time (no `--fixed-fps`), because two free-running headless processes would simulate at
different speeds. With `-- host golem shots DIR` under a display, the host saves a screenshot of the fight.

## Gotchas

- **Node paths are the address:** RPCs find their node by path, so knights must be named `Knight_<peer
  id>` and the boss keeps its name on every machine. Build the party in the same order everywhere
  (sorted ids).
- **Every move needs its message:** a new move must emit `action_started` where it starts, and
  `apply_action()` must replay it. Otherwise replicas won't do it, or will snap out of it.
- **New moves need keys:** a new kind of attack needs a key in `_move_key()` / `_move_from_key()` (the
  Hunter overrides these for its frenzy).
- **Owner-only effects:** anything a move does to someone else (dealing damage, starting or ending a
  critical hit on the boss) must happen only on the owner's machine. `_start_critical(target, false)`
  and the `net_puppet` guards in `_state_critical` are the pattern.
- **Boss replicas forward, they don't decide:** `take_hit`, `on_shot`, `begin_critical`,
  `receive_critical` and `end_critical` on a replica show the effect locally and forward it to the host.
- **Reloading in tests:** `Net.load_fight` reloads the scene. The network test swaps its own main
  instance instead, and disconnects `main._on_session_ended` before leaving, because otherwise the
  reload would restart the test.
- **Ports in the checks:** the combat test hosts briefly on port 24790 to check the menus;
  `tools/net-test.sh` uses 24711.
