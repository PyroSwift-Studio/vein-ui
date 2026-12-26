# Vein UI Agent Navigation

- **Engine contracts & specs**: Read `docs/native-tracer-contract.md`, `docs/identity-contract.md`, and `docs/framework-exam-budgets.md` before changing `engine/`, `host_*`, or `patches/`.
- **Blood toolchain pin**: Upstream `v0.0.22` source pin `0d07ddcf89721ce27cff19f8a346029fc0f28937` (see `README.md` for staging layout).
- **Deterministic invariants**: Run `scripts/check-invariants.sh` before committing or opening a PR.
- **Cross-platform verification**: Before marking any Windows or Linux lane `BLOCKED`, check configured remote build/test hosts (e.g., `~/.agents/hosts.md`, `~/.ssh/config`).
- **macOS onscreen timing gates**: Run AppKit/WindowServer foreground gates serially via `scripts/run-mac-onscreen-gates.sh <pin>` (keep offscreen and portable gates parallel).
- **Code review**: Consult `CODING_STANDARDS.md` during review.
