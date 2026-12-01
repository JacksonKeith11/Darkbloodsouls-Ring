# Online co-op

`scripts/net.gd` (autoload `Net`: sessions, the lobby's roster, starting a fight), `scripts/relay_peer.gd`
(class `RelayPeer`: the relay transport),
`scripts/knight_net.gd` (class `KnightNet`), `scripts/boss_net.gd` (class `BossNet`), the online parts
of `scripts/main.gd`, `scripts/player.gd`, `scripts/golem.gd` and `scripts/hunter.gd`, the online and
lobby screens in `scripts/menus.gd`, and `tests/net_test.gd` with `tools/net-test.sh`.

## How it works

- **Two transports for Godot's high-level multiplayer**, up to four knights, the host always peer 1:
  - **The relay (the default):** `RelayPeer`, a `MultiplayerPeerExtension` over a WebSocket to
    `wss://jacksonfkeith.com/netrelay/ws`. That's `app/gamerelay` in the website's repo
    (JacksonKeith11/PersonalWebsite). The host opens a room and gets a four-letter code (`Net.relay_code`);
    friends join with it. Nobody forwards a port.
    - The relay is a star: a client's packets go to the host, and the host's to one client, all, or
      all but one. That's the shape ENet has with a server, so SceneMultiplayer's server relay passes
      client-to-client traffic through the host, as it does on ENet.
    - Everything arrives reliably and in order: it's TCP, so the "unreliable" snapshots are too.
  - **Direct:** ENet over UDP port 24680, by IP address: on a LAN, a forwarded port, or a VPN.
  - There's no host migration: if the host leaves, the session ends for everyone.
- **Joining through the relay:** a relay player has no peer id until the relay answers ("hosted" or
  "joined").
  - `Net` polls the `RelayPeer` itself until then (`_process`, with a 12 s timeout), and only then makes
    it `multiplayer.multiplayer_peer`.
  - The peer holds back its "host connected" event until that next poll (`_held`), so
    SceneMultiplayer sees it.
  - A client says hello when peer 1 connects (`_on_connected`, guarded against saying it twice).
  - The relay's refusals (wrong code, full room, old version) end the session with its message.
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
    - A knight's attack travels as a move key (`light0`–`light4`, `heavy0`, `heavy1`, `transform_attack`,
      `roll_attack`, `backstep_attack`, `sprint_attack`, `skill`) plus its form; `_move_from_key()` finds the
      same move on the replica.
    - The golem's replicas start attacks when told (`attack_started`). Between attacks they play the
      walk or idle in the 20 Hz snapshot and follow its position.
    - The Hunter is a knight, so it travels by `KnightNet` like a player. Its kneel replays through
      `_break_poise` and its frenzy as an attack with the move key `frenzy`.
    - A boss's flinch is a `net_event` (`&"flinch"`, the side): the host decides it, replicas play it.
    - The Clockwork Knight is a `Golem` too: its winding (`tension`) rides in the snapshot (`tn`), and a
      swing that meets its shield rebounds on the attacker's own machine, where `take_hit` runs.
    - The Executioner is a `Golem` underneath, so it travels exactly like the golem. Its mark is a
      `net_event` (`&"mark"`, the knight's node name or `""`), which `BossNet` relays with `_event` and
      replicas apply in `apply_net_event()`.
    - Waking, phase two and death go through `BossNet` for every boss.
    - Versions: a client's hello carries its version (`Updater.current_version()`); the host refuses one on
      another release. Development builds have no version and never refuse each other.
    - The mode: the host's `Net.mode` (set in the lobby with `set_mode()`) travels with the roster
      (`_set_roster(roster, boss, mode)`) and the start (`_start(boss, mode)` sets `Game.mode`), so every
      machine applies it. The boss rush is offline only (`main.gd` clears `Game.rush` when `Net.active`).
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

`tools/net-test.sh [--relay] [golem|hunter|executioner|clockwork]` runs a real host and client on this machine for
each boss, then a round with three knights (`tests/net_three.tscn`: what one client does reaches the other through
the host). Every round runs at once, each on its own port (`DBR_PORT`, from 24720) and room-code file, so it takes
about 20 seconds; run it (or `tools/check.sh`) before pushing any change to the online code.
- `--relay` goes through a relay instead of ENet. `DBR_RELAY_URL` must name one: run the website's app
  (`python3 -m uvicorn app.main:app --port 8765` in that repo, after `pip install -r requirements.txt`),
  then `DBR_RELAY_URL=ws://127.0.0.1:8765/netrelay/ws tools/net-test.sh --relay`.
- The host leaves the room code for the client in `DBR_CODE_FILE`.

It covers:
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
  `tools/net-test.sh` uses 24711 and 24712.
- **The relay's protocol has two halves:** `RelayPeer.PROTOCOL` and the website's `relay.PROTOCOL` must
  match, and the game id `darkbloodsouls` must be in its `GAMES`. A change to the protocol needs both
  repos, deployed site first.
- **`MultiplayerPeer` has no public `is_server()`:** use `RelayPeer.is_hosting()` before the peer is
  handed to the multiplayer API, and `multiplayer.is_server()` after.
- **Godot's own TLS:** the game connects to `wss://` with Godot's certificate bundle, not the system's.
  A self-signed local relay needs `ws://`.
