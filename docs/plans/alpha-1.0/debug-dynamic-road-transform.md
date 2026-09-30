# Debug Session: dynamic-road-transform

- **Status**: CLOSED
- **Issue**: Dynamic road started below the platform, sloped downward,
  vehicles lost control, and fallen vehicles disappeared.
- **Resolution**: Removed the non-identity `DynamicRoad` scene transform.
- **Evidence**: Runtime probes were used during diagnosis and removed before
  release. Ephemeral `.dbg/` logs are not part of the release.

## Reproduction Steps

1. Run `res://Scenes/Levels/level.tscn`.
2. Observe the first generated road segments at the end of the starting
   platform.
3. Observe vehicle motion and whether fallen vehicles disappear.

## Hypotheses and Verification

| ID | Hypothesis | Result | Evidence |
|---|---|---|---|
| A | `DynamicRoad` has a non-identity parent transform that transforms world-space segment vertices a second time. | Confirmed | Before the fix, its rotation was `(13.59, 0.61, 8.24)` degrees. |
| B | The road-building camera starts with a downward rotation and directly produces a descending path. | Rejected | The camera rotation was zero and its tangent was `(0, 0, -1)`. |
| C | The logical road path remains at the expected height while generated collision geometry is displaced from it. | Confirmed | Logical `y=0`; transformed vertices were at `y=-5.88` and `y=-6.24`. |
| D | Vehicle disappearance is caused by off-road cleanup after the vehicle falls below the logical path. | Confirmed | All 20 vehicles crossed the 6 m vertical-drop limit before removal. |

## Verification Conclusion

The non-identity `DynamicRoad` transform introduced in commit `8ee4edf`
rotated world-space mesh and collision vertices a second time. The path
remained unrotated, so vehicles steered toward a logical surface that no
longer matched the physical road, fell, and were then removed by the intended
off-road cleanup.

After the fix, `DynamicRoad` reported zero rotation and logical and rendered
segment positions matched at `y=0`. After approximately 10 seconds, 19 of 20
vehicles remained on the level; one vehicle that later left the road was
removed by the existing cleanup behavior.
