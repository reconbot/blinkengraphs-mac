# Hovering a graph reads it as on Windows

**Status:** accepted

The owner asked for Windows' graph hover on the Mac. Every History graph in the Panel and every latency chart in the Network window now does what Windows' does (win crates/panel `hover_values`, `hover_marker`): a guide line at the hovered bucket, a dot on each line at the value it reports, and a tooltip at the pointer with how long ago that bucket was, then each line's name and value in its color. A bucket reads `not measuring` when Paused, `lost` when it has no value, and `—` where the line has no bucket.

- **What was drawn, not the pointer's height:** the readout is the bucket under the pointer, so it matches the line.
- **One tooltip layer:** a graph reports its readout through a preference, and the Panel and the Network window draw it above everything, so a 44 pt graph's tooltip can spill over the card beside it.
- **Screenshots:** CI has no pointer, so `graphHoverPreview` hovers every graph at 70 % of its width in the `hover-*` renders (ADR 0010).
