#!/usr/bin/env python3
"""Report wall-clock frame pacing over the same battle interval in one or more --bench-frames CSVs."""

import argparse
import csv
import math
from itertools import accumulate, groupby
from pathlib import Path


def frames(path, start, end):
    previous = -math.inf
    with path.open(newline="") as stream:
        for row in csv.DictReader(stream):
            t, ms, gpu = (float(row[k]) for k in ("simulation_s", "frame_ms", "gpu_ms"))
            if not (math.isfinite(t) and math.isfinite(ms) and math.isfinite(gpu)):
                raise ValueError(f"{path} has a non-finite measurement")
            if ms <= 0 or t < previous:
                raise ValueError(f"{path} has a non-positive interval or time going backwards")
            previous = t
            if start <= t < end:
                yield t, ms, gpu


def report(label, rows):
    # Match the in-game percentile indices. FPS is total frames divided
    # by wall time, so a long stall gets its full weight.
    times = sorted(row[1] for row in rows)
    n = len(times)
    elapsed = sum(times)
    late = sum(ms > 1000 / 60 for ms in times)
    percentiles = [times[int(n * p)] for p in (0.5, 0.95, 0.99)]
    metrics = [elapsed / 1000, 1000 * n / elapsed, *percentiles, times[-1],
               100 * late / n, sum(row[2] for row in rows) / n]
    print(f"{label:18} {n:7d}" + "".join(f" {v:7.2f}" for v in metrics))


def slowest(rows, window_us):
    """Return the minimum completed frame count and start offset in a full window."""
    # The CSV records microseconds. Keep exact boundaries for frames that
    # arrive right as a window ends. Only the departure of a frame from the
    # left of (start, start + window] can reduce the completed frame count.
    ends = list(accumulate((round(row[1] * 1000) for row in rows), initial=0))
    right = 0
    worst = None
    for left, start in enumerate(ends):
        stop = start + window_us
        if stop > ends[-1]:
            break
        while right + 1 < len(ends) and ends[right + 1] <= stop:
            right += 1
        if worst is None or right - left < worst[0]:
            worst = right - left, start
    return worst


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("paths", type=Path, nargs="+")
    parser.add_argument("--start", type=float, default=0, help="first simulated second to include")
    parser.add_argument("--end", type=float, default=math.inf, help="first simulated second to exclude")
    parser.add_argument("--bucket", type=float, help="also group frames by this many simulated seconds")
    parser.add_argument("--pool", action="store_true", help="combine frames across repeated runs")
    parser.add_argument("--slowest", type=float, action="append", default=[], metavar="SECONDS",
                        help="find the fewest frames in any complete wall-clock window, repeatable")
    args = parser.parse_args()
    if any(s < 1e-6 or not math.isfinite(s * 1e6) for s in args.slowest):
        parser.error("choose finite windows of at least one microsecond")
    if not args.start < args.end or (args.bucket is not None and not 0 < args.bucket < math.inf):
        parser.error("choose a positive time interval and bucket size")
    print("run                 frames  wall_s     FPS  med_ms  p95_ms  p99_ms  max_ms  late_%  GPU_ms")
    pooled = []
    for path in args.paths:
        try:
            rows = list(frames(path, args.start, args.end))
        except (OSError, KeyError, TypeError, ValueError, csv.Error) as error:
            parser.error(f"cannot read {path} ({error})")
        if not rows:
            parser.error(f"no samples from {path} in this interval")
        report(path.stem, rows)
        if args.bucket:
            for i, group in groupby(rows, lambda row: math.floor(row[0] / args.bucket)):
                report(f"  {i * args.bucket:g}s", list(group))
        for seconds in args.slowest:
            window = round(seconds * 1e6)
            result = slowest(rows, window)
            if result is None:
                print(f"  slowest {seconds:g}s    sample too short")
            else:
                count, start = result
                print(f"  slowest {seconds:g}s    {count} frames, {count * 1e6 / window:.2f} FPS"
                      f" at +{start / 1e6:.3f}s wall time")
        if args.pool:
            pooled.extend(rows)
    if pooled:
        report("pooled", pooled)


if __name__ == "__main__":
    main()
