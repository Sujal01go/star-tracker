---
name: AstroTrack Alpine Slate
description: A precision Swiss observatory instrument interface built on matte carbon slate, glacier ice-blue optics, and amber active reticles.
colors:
  background: "#090B0E"
  surface: "#12151B"
  surface-raised: "#181C24"
  surface-muted: "#0E1116"
  line: "#272C36"
  hairline: "#C8D4E31A"
  text-primary: "#EEF2F7"
  text-secondary: "#8AC6E0"
  text-muted: "#7F8A9A"
  accent: "#8AC6E0"
  action: "#A7D8EE"
  action-strong: "#D8EFFA"
  amber: "#F29E4C"
  live: "#68C49E"
  danger: "#E66E6E"
  night-background: "#0A0202"
  night-surface: "#160404"
  night-accent: "#FF3B30"
---

## Overview

AstroTrack follows the **Alpine Slate** design system: a matte carbon-slate sky atlas and field instrument inspired by Leica optical HUDs and Flighty's glanceable typography.

- **Carbon & Slate Surfaces:** Layered `#090B0E` → `#12151B` → `#181C24` with whisper-thin `0.75px` cool-silver hairlines.
- **Glacier Ice-Blue Optics:** Fine `#8AC6E0` constellation lines, active bars, and primary selection states.
- **Optical Amber Highlights:** `#F29E4C` exclusively for the active finder reticle, peak-altitude markers, twilight indicators, and setting states.
- **Tabular Instrumentation:** Every live readout (Az, Alt, FOV, LST, magnitudes, distances, timings) uses `FontFeature.tabularFigures()` for jitter-free alignment.
- **Night Vision Mode:** Preserves dark adaptation with a deep ruby `#0A0202` / `#FF3B30` palette.
