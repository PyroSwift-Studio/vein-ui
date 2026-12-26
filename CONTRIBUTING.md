# Contributing

## Checks before opening a PR

Run the static invariants script locally:

```sh
./scripts/check-invariants.sh
```

CI runs this script on every pull request and push to `main`.

If your change touches `engine/`, `host_*`, `web/`, or `patches/`, run the relevant gate scripts against the pinned Blood `v0.0.22` toolchain (`0d07ddcf89721ce27cff19f8a346029fc0f28937`) described in [README.md](README.md). On macOS, run onscreen AppKit/WindowServer timing gates serially via `scripts/run-mac-onscreen-gates.sh <pin>`.

## Pull request guidelines

- Keep each PR focused on one logical change. Split multi-ticket work into stacked PRs rather than one large diff.
- Keep `engine/*.blood` free of platform host references.
- Do not hardcode local user paths or private hostnames in scripts or docs.
- Report unverified hardware, accessibility daemon, or soak lanes honestly as `BLOCKED` or `PARTIAL`. See [CODING_STANDARDS.md](CODING_STANDARDS.md) for review expectations.
