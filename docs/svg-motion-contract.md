# Scriptless SVG motion (#39)

`vein_assets.normalize_motion` compiles a deliberately narrow SVG source
and a separate typed declaration of tracks into an owned `MotionIcon`.
`icon.sample(elapsed_ns)` evaluates that fixed representation on the shared
`AnimationClock`; a `MotionMoment` contains the complete pose and next elapsed
boundary. `Handoff.request_motion(stamp, moment)` requests its raster on the
existing bounded preparation handoff. No additional worker, timer, native
texture authority or retained scene is introduced.

## Accepted authoring subset

The XML is a single `<svg width='N' height='N'>` with optional exact SVG
namespace and **one** self-closing `<rect id='N' x='N' y='N' width='N'
height='N' fill='#RRGGBB'/>`. Coordinates, dimensions and ID are decimal
integers; the positive target ID is 1–256. Both base and destination canvas
are at most 256×256; the base rectangle must be nonempty and inside its canvas.
Only whitespace text is allowed; duplicate attributes and unknown elements or
attributes are rejected. No XML-derived URLs, entities, scripts, event handlers,
styles, CSS, foreignObject, fonts, path morphing, inline SMIL, external resources,
DOM, or arbitrary code. No promise to parse SVG `<animate>` or `<animateTransform>`.
The authored tracks are data, not executable callbacks. The strict XML source
is scanned only at normalization and is not retained in the sampled pose/job.

Each `MotionTrack` identifies the sole numeric rect ID and one property. At
most eight distinct properties (no additive tracks/duplicate ownership), each
having 2–8 strictly increasing `MotionKeyframe` values including both zero and
the common duration. Values use integer thousandths:

| Property | Meaning | Range |
|---|---|---|
| Opacity | straight alpha multiplier | 0–1000 |
| Red/Green/Blue | individual sRGB byte channel | 0–255000 |
| TranslateX/Y | SVG user units | −256000…256000 |
| Scale | uniform scaling around SVG origin | 0–4000 |
| Rotate | degrees around SVG origin | −360000…360000 |

Defaults from the base XML are its opaque fill and identity transform.
Transform order is scale, rotate, translate, then destination extent scaling
(independent X/Y; this is not general SVG preserveAspectRatio). Transformed
geometry may be clipped at canvas edges. Linear interpolation computes signed
integer delta × local elapsed / segment duration, truncating toward zero;
color is in encoded sRGB channel space, rounded to the nearest byte for raster.
Discrete interpolation holds the preceding value on each half-open interval.
There is no easing spline, event expression, arbitrary transform origin,
relative time offset, per-track cycle duration, additive composition or morph.

Duration and adjacent keyframes must be at least 16ms; duration at most 60s.
Repeats includes the initial cycle (1–1024); 0 means indefinitely repeating.
A nonterminal exact cycle boundary uses time zero of the new cycle. At or after
the finite end, `Freeze` evaluates the final keyframe and `Remove` selects the
base XML pose. These are terminal samples with no next deadline. Every sample
is independent of preceding requests or dropped frames. Linear changing segments
suggest the earlier of 16ms ahead and the next key boundary; discrete/constant
segments suggest their next key boundary. The scheduler converts `moment.next_ns`
via the shared clock, never the timestamp on an earlier coalesced completion.

## Work and publication

The raw XML cap is 65,536 bytes. Work per sample is at most 8 tracks × 8 keys;
no unbounded loop even for large timestamps. Raster directly calls Blood SVG's
`build_rect_path`, `tf_scale/rotate/translate`, `raster_fill_solid` and
`canvas_into_surface` using a fixed-path capacity of 8 and one rectangle, not a
new SVG document or renderer. One destination canvas and one raster scratch plus
straight-alpha output are bounded by the existing dimensions and the four-edge
primitive. This is a payload/work bound, not a bound on process RSS/time. No
frame-array cache or speculative pre-render. No text or remote resource access.

The common Handoff owns at most one active and one pending job. Motion jobs
carry only a copied fixed-sized typed moment and empty encoded bytes. Exact
matching `Stamp` (owner/source/device/extent) plus normalized pose deduplicates
already requested or prepared states: `request_motion` returns false without
new work. A changed source, device or extent is a new key. Cancellation or any
other format request invalidates motion deduplication. An outstanding job cannot
be freed by a newer/stale completion. Use `finish_sample` to verify exact current
ticket and stamp before upload; a rejected request must not publish pixels.
When host texture ownership changes outside this flow, cancel before re-request.

Hidden clock samples are absent; pause freezes position; reduced motion selects
the time-zero poster and suppresses deadlines; cancel on hide/pause/restart or
remove in accordance with #36's shared contract. Same-pose poster/loop samples
do not require reraster. The logical fixture preserves one retained `View.image`
key and geometry across samples, and cancels/removes it without continuous demand.

## Evidence lanes

`scripts/svg-motion.sh <Blood-v0.0.22-directory>` uses the pinned archive/source,
with the existing isolated GIF accessor patch, and runs static, identity, async,
GIF and SVG-motion regression tests. The native fixture uses a real CPU worker,
checks independently authored pixels at fixed times, and attempts a **Headless**
window readback (never visible). A closed Headless open is explicitly reported
as exit 10, not as GPU success. Device/driver recovery, native receipt/lifetime,
and display-confirmed qualification remain separate integrated tickets.
