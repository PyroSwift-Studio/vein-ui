# Vein UI Coding Standards (Review)

Mechanical invariants (engine portability grep, RC-21 manifest checksums, LF/AppleDouble hygiene, script syntax) are enforced deterministically by `scripts/check-invariants.sh` and CI. This file covers reviewer judgement calls only.

## Evidence & Platform Honesty
- Report missing physical hardware, unavailable TCC/accessibility daemons, or shortened soak windows explicitly as `BLOCKED` or `PARTIAL` in compatibility matrices and evidence logs.
- Treat offscreen GPU readback and browser-composed Web lanes as distinct from physical display scanout; state the boundary explicitly.
- When reporting CPU or frame-timing metrics, separate application CPU from external driver/UMD spin threads while keeping total CPU visible.

## Scope & PR Structure
- Keep commits and pull requests scoped to logical, open-source-reviewable topic slices; split multi-ticket Specs into bottom-up stacked PRs rather than monolithic diffs.
- Preserve linear/ownership safety and deferred-receipt boundaries defined in `docs/identity-contract.md` and `docs/native-tracer-contract.md`.
- Check latency, memory, and realization budgets against `docs/framework-exam-budgets.md` when touching layout, collections, spatial canvas, or host loops.
