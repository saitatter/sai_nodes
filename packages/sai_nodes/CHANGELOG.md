# Unreleased

- Snap dragged connections to the nearest compatible port, highlight ports that
  accept the connection, and replace the connection of a single-connection port.
- Rename a frame by double clicking its title, and move nested frames and
  comments with it while leaving nodes it only passes over in place.
- Give the context menu icons, shortcuts and sections, and let hosts edit it with
  `contextMenuActions`.

# 1.0.0

- Replace the old API and formats with immutable GraphDocument authoring.
- Add declarative definitions, tracked resolution, typed ports and diagnostics.
- Add atomic commands/history, generic clipboard and host dependency hooks.
- Add a virtualized shared-geometry Flutter canvas and external execution visuals.
- Remove the old event bus, prototypes, embedded runner and shader grid dependency.
