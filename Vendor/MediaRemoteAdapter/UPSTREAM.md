# MediaRemote Adapter provenance

- Upstream: <https://github.com/ungive/mediaremote-adapter>
- Version: `v0.7.6`
- Source commit: `3ac3d4bdf862c7b5399b4fba4df5689f5c38609a`
- License: BSD 3-Clause (`LICENSE` in this directory)

The sources are vendored so Notchda can produce a reproducible, universal
`MediaRemoteAdapter.framework` without downloading build dependencies.

## Notchda changes

Notchda adds a `feedback like|dislike` command. Unlike the generic `send`
command, it rereads raw now-playing metadata, verifies the advertised feedback
capability, and sends the current track and optional station identifiers in the
MediaRemote `userInfo` dictionary.
