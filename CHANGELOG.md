# Changelog

All notable changes to this project will be documented in this file.

## [1.1.0] - 2026-12-09

### Added
- Zoom for the boards whose cells are under 7 mm (size 8, and 6 in
  landscape): title-bar menu → "Zoom in on the board" shows part of the
  board magnified, cells about 8 mm wide; drag on the board to move the
  view, a grey dashed edge marks where the board goes on. Taps act on the
  cell under the finger. "Show the whole board" goes back; the choice is
  kept. Smaller boards are unchanged.
- "Suggest a move" in the menu, against the computer on your turn: the
  engine looks for your best move at the Hard level (no longer than its own
  Hard move) and shades that cell on the board without playing it. The next
  move, undo or new game clears it.

### Changed
- Picks up game-common 1.24.0: the shared Display setting (larger text,
  thicker grid lines, landscape controls on the left), Records and Daily
  Challenge solves, board zoom where cells are small.


## [1.0.2] - 2026-12-09

### Changed
- Picks up game-common 1.23.0: timers and play time stop while the reader
  sleeps, and a saved game that can no longer be read offers to start a new
  one instead of keeping the game from opening.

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
