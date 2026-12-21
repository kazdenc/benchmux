# Bench design

How Bench's own chrome looks and behaves: the rail, tab strip, divider and workbench. The terminal itself follows the user's Ghostty theme. This file covers what is specific to Bench; the maker's general design rules apply around it.

## Color

- The terminal theme owns the canvas. Chrome sits beside it in system colors (`separatorColor`, `secondaryLabelColor`) so it reads right on any theme, light or dark.
- The accent color (system blue by default) means one thing: a workspace is waiting on you. Nothing else uses it, so a blue dot in the rail always means "look here".
- Red means a command failed. Gray marks the finished and idle states. A port number in secondary text means a dev server is running.
- Hover, drag and selection states are neutral: a darker gray or primary text, never the accent.
- Workspace icon tiles are the one place with free color, picked by the user from the icon palette.

## Divider

- A 1pt separator line inside a 7pt grab strip that continues the terminal background.
- Hover or drag: the line thickens to 2pt and turns `tertiaryLabelColor`. It goes back as soon as the pointer is off the strip, including when the strip moves away from a still pointer.
- The resize cursor shows across the whole strip and stays on during a drag.
- Double-click snaps the workbench to its 375pt minimum.

## Type

- System font, sentence case everywhere. Tabs use `callout`, rail section headers `subheadline` semibold in secondary, and marks `caption`.
- Secondary information uses a smaller size or a muted color. Never all caps.

## Motion

- State changes ease out over 0.12s. Dragged rows and tabs follow the pointer with no lag; their neighbors slide out of the way.
- Nothing animates on its own.

## Layout

- Rail, terminal and workbench sit side by side. The terminal is at least `minTerminalWidth` wide and the workbench at least 375pt.
- One separator line runs under the tab strip and the workbench toolbar, unbroken across the divider.
