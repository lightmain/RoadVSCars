# Versioning

Road vs Cars uses prerelease milestone versions in the exact form
`alpha-X.Y`, for example `alpha-1.0`.

## Source of Truth

- `VERSION` contains the current released version.
- `CHANGELOG.md` summarizes each released milestone.
- `docs/plans/<version>/` contains the approved specifications, plans, tasks,
  checklists, and supporting records for that milestone.
- An annotated Git tag with the same name marks the release commit.

## Release Procedure

1. Finish and verify the milestone implementation.
2. Set `VERSION` and update `CHANGELOG.md`.
3. Archive the milestone documents under `docs/plans/<version>/`.
4. Commit the release state.
5. Create an annotated tag named `<version>` on that release commit.
6. Develop the next milestone after the release commit so the tag remains
   immutable.

Planning documents for an unreleased milestone do not change `VERSION`.
