# Changelog

All notable changes to this project will be documented in this file.

## [1.0.1] - 2026-12-09

### Changed
- Picks up game-common 1.22.1: the category table knows the games released
  on 2026-11-30. No change to this game.

## [1.0.0] - 2026-11-30

### Added
- First release: Havannah on a hexagon of side 5, 6 or 8, for two players
  or against the computer at three levels (Monte Carlo tree search with
  RAVE, the method of Y and Hex; playouts stop at the first ring, bridge or
  fork; win in one taken, loss in one blocked). Rings are detected at the
  stone that closes them, checked against a flood fill in the specs. Undo,
  auto-save.
- Needs game-common 1.21.0 (hex_grid).
