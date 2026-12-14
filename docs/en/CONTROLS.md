[한국어](../ko/CONTROLS.md) | [English](CONTROLS.md) | [日本語](../ja/CONTROLS.md)

# Gakumas VR controls

This guide uses the v0.178.10 defaults and **Meta Quest 3 Touch Plus controllers**. Controller artwork comes from [Meta Quest Hardware Art 1.8](https://developers.meta.com/vr/downloads/package/oculus-controller-art/). See the [original artwork, source, and terms](../images/meta-quest-touch-plus/SOURCE.md).

<table>
<tr><th width="240">Left stick · Move</th><th width="240">Right stick · Turn and tilt</th></tr>
<tr><td colspan="2" align="center"><img width="440" src="../images/meta-quest-touch-plus/Quest_03.png" alt="Meta Quest 3 Touch Plus controllers"></td></tr>
</table>

Updates keep your saved movement hand. [Diagram for right-stick movement (previous default)](../images/vr-controls-en.png)

## Button locations

- **Stick:** tilt with your thumb to move/turn, or press inward to click.
- **Trigger:** the front button pulled with your index finger. The right trigger selects and drags.
- **Grip:** the side button pressed with your middle finger. Left Grip controls the panel/VR settings; right Grip provides World Grip.
- **A/B are on the right; X/Y are on the left.** The right Meta button and left menu button are not the mod's recenter binding. **Click the left stick** to recenter the mod's view.

## Default controls

| Input | Action |
| --- | --- |
| Tilt the left stick | Move through 3D space relative to your view. Looking up or down while moving forward also moves you in that direction. |
| Click the left stick | Recenter relative to the game camera and clear accumulated stick movement, turning, and World Grip movement. |
| Press and release the left Grip quickly | Toggle the hand-mounted auxiliary panel in 3D scenes. |
| Hold the left Grip for about 0.8 seconds | Open or close the in-headset VR settings menu. |
| Tilt the right stick | Turn the view horizontally or vertically. The default snap step is 30°. |
| Click the right stick | Switch between following the game camera and using a fixed viewpoint. |
| Hold the right Grip and move your hand | World Grip shifts the viewpoint opposite your hand movement. Release Grip to stay at the new position. |
| Aim the right controller | Point the ray at the game panel or VR settings. |
| Right Trigger or A | Select what you are pointing at. On the game panel, hold and move to drag. |
| Right B | Send Back (Esc) on the game panel or close the VR settings menu. |

## Using VR settings

- A and B at the top of the menu select post-processing presets. **Apply** updates the current session. **Save** applies the changes and stores them for future sessions. Some settings are marked **Next session**.
- **Close** or B discards unapplied changes. The menu captures controller input while it is open.
- Changing the movement hand swaps the sticks used for movement and turning. The left stick click still recenters, and the right stick click still toggles camera follow.
- Moving the pointer to the left hand makes X/Y the default select/back buttons. Long Grip follows the configured panel hand. World Grip uses the right Grip when the panel is assigned to the left hand.

Stick navigation and World Grip are available in 6DoF scenes. Flat screens appear automatically on the front panel. With the default settings, the Windows game window must be focused for game panel input.

## Vertical movement and fine positioning

The left stick follows your current view direction. **Use right-hand World Grip for vertical movement and fine adjustments.** Hold right Grip and move your hand: the viewpoint moves in the opposite direction. Release to keep the new position.

## Character contact, jiggle, and haptics

The full build includes hand display and contact, deformation, jiggle, haptics, and marker settings. In the configurator's **Character contact** tab, read the notice to the end and agree before using contact features. Consent is recorded once per user; reactions remain blocked before consent even with previously enabled settings. No button triggers automatic character contact. Move your hands to make contact in supported scenes; responses vary by character and outfit.

[Usage](USAGE.md) · [Installation](INSTALLATION.md) · [Project README](../../README.md)
