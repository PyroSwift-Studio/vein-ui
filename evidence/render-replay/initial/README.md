# Superseded initial candidate (not qualified)

Initial commit `7ede96aaa64c8f483a169fede235da7268c70fc3`; these logs/hash manifest
record its actual logical tests and offscreen run. Independent review found a
P1 flaw: a public `Tree.present_offscreen` verified only the Tree stamp, not
which Window encoded its frame. Passing a different Window mixed quads/assets
with Tree text, and a FakeShell-prepared Tree could be forwarded into a Window.
These initial positive pixels did not disprove the API problem and are not
final evidence. The repair removes the public forwarding API, stages a private
fixture ownership path, and tests former bypasses as compiler refusals.
