# Changelog

All notable project milestones are recorded in this file.

## [alpha-1.0] - 2026-09-30

### Added

- Runtime-generated 3D roads with adaptive segments, continuous surface
  materials, lane markings, collision geometry, and sampled path data.
- AI-controlled vehicle fleet with selectable vehicle variants, target-speed
  variation, observer camera selection, and runtime telemetry UI.
- Shared vehicle-control and road-path helpers with GdUnit4 regression tests.
- Specification, implementation, and validation records for completed
  alpha-1.0 features under `docs/plans/alpha-1.0/`.

### Fixed

- Restored the dynamic-road node to an identity transform so world-space path,
  mesh, and collision geometry remain aligned.
- Increased road-builder acceleration to the intended runtime value.
