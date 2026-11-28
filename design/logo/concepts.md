# Followspot logo concepts

Three app-icon concepts (1024×1024, plate at x/y 100..924, corner radius 185) with matching 18×18 menu-bar template glyphs. Previews are in `renders/` (`contact-sheet.png` shows all three at 512, 32 and 16 px; `menubar-sheet.png` shows the glyphs at 288 and 18 px).

## Concept 1: Beam (`concept-1.svg`, `concept-1-menubar.svg`)

A lamp in the upper-left corner throws a cone of light that lands as an elliptical pool on a dark stage. It is the theatre followspot seen from the house, and it is also what the app does: one lit area on a dimmed surface. Palette: plate `#262B57` to `#0A0C1D`, beam `#FFF6D6` fading to `#FFD877`, pool `#FFFDF2` / `#FFE9A3` / `#FFCF5C`, glow `#FFC94D`. It holds at small sizes because it is two shapes with strong value contrast: a pale diagonal wedge and a bright ellipse on near-black. At 16 px the lamp dot disappears, but the wedge and pool still read as a spotlight.

## Concept 2: Cut-out (`concept-2.svg`, `concept-2-menubar.svg`)

A literal picture of the app: a warm "screen" is covered by a dark dim layer with a crisp, white-rimmed circular hole, and two progressively dimmer echoes of the hole trail behind it to show it moving. Palette: content gradient `#FF5C7A` to `#FF9A3D` to `#FFE066`, dim layer `#23253A` to `#0D0E18`, rim `#FFFFFF`. It is the strongest of the three at 16 px, because a single saturated disc on black survives any downscale, and the trail remains visible as a soft smear. The echoes are kept nearly as large as the main disc on purpose: a first draft with small, shrinking trail circles read as a magnifying glass with a handle, which is exactly the shape to avoid.

## Concept 3: Lamp (`concept-3.svg`, `concept-3-menubar.svg`)

The followspot instrument itself: a stubby lamp head on a stand, tilted down, throwing a wide beam across the plate. Palette: plate `#5A2A82` to `#1D0F38`, lamp body `#FFFFFF` to `#E4DCF2`, stand and rear cap `#B9A6DA`, beam `#FFF3C2` fading to `#FFC94D`. The white body against violet gives it a clear silhouette at 32 px, and the purple sets it apart from the many dark-blue utility icons. It is the weakest at 16 px: the stand thins to a pixel and the head becomes a white blob with a wedge. A first draft aimed upward looked like a telescope; aiming it down fixed most of that, though some people may still see a camera or projector.

## Recommendation

Concept 1 for the app icon and the menu-bar glyph. It is the only one that explains the name without a caption, it matches the app's main mode, and its glyph is the most legible of the three at 18 pt.

The costs are real, though. A beam and a pool is the most conventional idea here, so it is the least ownable, and I have not checked it against existing icons on the Mac App Store or GitHub. Concept 2 is more distinctive and scales better, but out of context it can read as a sun, an eclipse or a record button, and it says nothing about theatre. If distinctiveness matters more than instant recognition, pick 2. Concept 3 is charming at large sizes, but I would not ship it as the primary mark because of the 16 px result.

## Known limits

- The plate is a plain rounded rectangle (`rx=185`), not Apple's continuous-curvature squircle. For a release build, mask the artwork with the official icon template.
- Each menu-bar glyph uses partial alpha for the beam or trail. That works for `NSImage` templates, but the 40% areas get faint in an inactive menu bar. If that bothers you, drop the translucent shape or outline it.
- Renders were made with Quick Look and downscaled with ImageMagick; nothing was tested in a real menu bar or Dock, in light and dark appearance.
