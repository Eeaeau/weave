# Spiders

A turn based jam project inspired by worms, but with spiders building webs between branches.

## Project layout

```text
project.godot
src/
  game/                         Match composition root
  features/
    spiders/                    Spider scenes, movement, and leg animation
    collectibles/               Shared collectible scene and data parents
      insects/                  Catchable insects and silk refills
      weapons/                  Equippable weapons and projectiles
    web/                        Web nodes, strands, and triangle surfaces
    world/maps/branch_canopy/   Branches, layered backgrounds, camera, and wind
    ui/                         Title, settings, input, pause, game over, match HUD
    multiplayer/                Lobby lifecycle, commands, state, and replication
assets/                          Assets shared across features
addons/                          Optional Godot plugins
docs/                            Settings and deployment notes
tests/                           Godot smoke checks
tools/                           Local quality checker
```

Keep a scene, its script, and assets used only by that scene in one feature folder. This lets a feature move or be removed without chasing files across the project. Use top-level `assets/` for files shared by several features. Empty placeholder folders contain `.gitkeep` so they remain visible in Git.

The match plays in world X/Y: X is horizontal, Y is vertical, and Z provides depth for the 2.5D presentation. Its visible objects are flat `Sprite3D` nodes. The camera uses orthographic zoom at a fixed depth; background layers move by different amounts during pans to retain parallax. Spiders can traverse and build webs, and wind events carry collectible weapons and insects toward them. `BaseSpider3D` is the shared spider scene, while weapons and insects share `CollectibleData` and `Collectible3D` parents.

To edit a branch, open `src/features/world/maps/branch_canopy/branch_web.tscn`. It is authored upright in X/Y and contains the assembled `branch_visual.tscn`, the web anchor markers, and the starting web edges, so you can place anchors and see the initial web against the artwork. Select two `WebAnchors` markers in the Scene tree or 3D viewport, then use **Project > Tools > Connect Selected Web Anchors**; the matching Remove command deletes an edge. Both support Undo. Edit `branch_visual.tscn` to rearrange the shared sprites. Branch Canopy instances `branch_web.tscn` twice and mirrors the right instance. Coloured editor-only rings show every anchor without selecting it. Add new markers at the end of `WebAnchors` so existing strand indices remain stable. Each player's runtime web also sees the other branch's anchors, allowing strands to cross between them. To set where windborne items enter and cross the web, select `WindEvent/WebPlane/LeftDropArea` or `RightDropArea` in Branch Canopy and move, rotate, or scale each editor-visible rectangle independently.

Planned work is tracked in [GitHub Issues](https://github.com/Eeaeau/weave/issues) and the [project board](https://github.com/users/Eeaeau/projects/3/views/2).

For movement and web tuning, run `src/features/spiders/examples/locomotion_tuning.tscn` with F6 in Godot. It compares the old grouped gait with the current contact gait, using the same components as the game. Space switches automatic/manual movement, WASD moves, E equips a launcher, F2 shows contacts, F3 switches web/free targeting, F4 toggles local strand pull, and F5 toggles global sag/depth sway. The sliders are temporary adjustments; the accepted defaults live on the spider and web deformation components. Deformation is cosmetic and leaves gameplay collision geometry unchanged.

Global web motion uses at most 24 by 24 control points per web. The `rings` and `curve_segments` appearance settings control the visible strands independently. Local foot pull and the global weight, tension, damping, sag and depth controls remain available in the tuning scene.

## Online play

Choose **Play > Online > Host Lobby** and share the six-character code. Your friend chooses **Join Lobby** and enters it. Both players select **Ready** to start the three-second countdown; select **Unready** to cancel it. The host chooses the map and item drop count. If either player disconnects, the online match ends.

Choose **Play > Local** for a shared-screen match with the same game settings. See [multiplayer setup and checks](docs/multiplayer_setup.md) for developer credentials and automated host/guest tests.

## Local checks and export

Run `python tools/check.py` on Windows, Linux, or macOS with Python and Godot 4.7.x or 4.8.x installed. Pass `--godot /path/to/godot` if needed. The checker downloads a pinned and checksum-verified gdstyle binary, checks formatting and warnings, imports the project, then runs gameplay, menu and multiplayer tests. Logs and tools live under ignored `build/`.

For a focused multiplayer check, run `python tools/check_multiplayer.py --scenario forest` to test mixed weapons and leaf cover or use `--scenario forest-crawler` to test guest detonation. Each starts a local host and guest. In the lobby, the host can select Forest and players can equip their weapon with **3**. Each leaf blocks up to three shots and loses one pip each round.

The itch.io workflow builds and deploys changes on `main` after checks pass. Configure its encrypted Actions secrets before enabling deployment; see [itch deployment](docs/itch_deploy.md). Feature builds can be run manually. GitHub quality checks run on pull requests or manually, while local checks are available for every edit. Godot's `.godot/` cache and other machine-specific files are ignored.
