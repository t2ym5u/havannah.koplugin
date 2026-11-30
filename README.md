# havannah.koplugin

Havannah for [KOReader](https://github.com/koreader/koreader).

## Screenshot

![Screenshot](images/havannah.png)

## Rules

Two players take turns placing a stone on an empty cell of the hexagon;
Black starts. Win with one of three shapes made of stones touching each
other:

- **Ring** — a loop round at least one cell (whatever is in it)
- **Bridge** — a group joining two of the six corners
- **Fork** — a group touching three of the six sides (corner cells belong to
  no side)

A full board with no winner is a draw (rare).

## Features

- **Three sizes** — sides of 5, 6 or 8 cells
- **Against the computer or a friend**; against the computer, play Black or
  White
- **Three computer levels** — Monte Carlo tree search with RAVE, as in Y and
  Hex, 60 / 500 / 6 000 playouts capped at 1 to 2.5 seconds; it always takes
  a win in one and blocks one. Measured on side 6 at e-reader speed: Medium
  beat Easy 10/10, Hard beat Medium 8/10
- **The winning shape** is named and its group shaded
- **Undo** (takes back the computer's reply with your move), **auto-save**

## Installation

1. Download `havannah.koplugin.zip` from the [latest release](../../releases/latest).
2. Extract it into KOReader's `plugins/` directory.
3. Restart KOReader.
4. Open the menu → **Tools** → **Games** → **Board games** → **Havannah**.
