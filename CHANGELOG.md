# Changelog

All notable changes to this project will be documented in this file.

## [1.1.2] - 2026-12-09

### Changed
- Picks up game-common 1.26.0: countdowns and timers measure fractions of a
  second (a round ends on time), and in the board zoom several short drags
  add up.

## [1.1.1] - 2026-12-09

### Changed
- Picks up game-common 1.25.0: board zoom with clue bands on every side,
  board refreshes through the screen.
- Zoomed in, the view moves onto the AI's stone and onto a suggested move when
  they are out of view, as in Go.
- A stronger computer at Hard, in the same time: its search is now Hex's (each
  position keeps arrays of its legal moves, Hex's RAVE weighting and prior),
  stones are placed without making tables, about 2.6 times as many playouts a
  second, and Hard keeps its search tree from one move to the next (capped at
  about 8 MB). Against the old engine at Kobo speed, from random openings,
  Hard won 146-64 on side 6 and 38-18 on side 8. Easy and Medium keep their
  old strength (207-213, 220-200) and answer sooner. The check for a win or a
  loss in one no longer copies the board for each cell: Hard's slowest move on
  side 8 goes from about 3.6 s to its 2.5 s cap on a Kobo.
  `test_ai_engine_spec.lua` checks the stone placing and that check against
  the board's, and the tree reuse.
- Thick grid lines from the shared Display setting (title-bar menu →
  Display) now reach the cell outlines and the board's thick edge. Thin grid
  lines draw exactly as before.

### Fixed
- Closing the game frees the search tree Hard keeps between its moves
  (several MB on a large board), instead of keeping it until the next game.
- A move, undo or the computer's move now repaints the board through the
  screen. It marked only the board widget dirty, which KOReader does not
  repaint (it showed only because the status line repainted the whole screen);
  `test_refresh_spec.lua` checks it.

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
