# Measuring SwiftDraw as a library

See [the paired measurements](RESULTS.md#revision-fde96e2) for the
published Apple runtime, including raw samples, the release configuration
and the costs of drawing international text.

Run the same optimized command-line client on macOS against two separate
checkouts. Use Xcode, Swift 6.2 or later and Python 3.10 or later. The client
and list of inputs come from this directory for both builds. The twelve SVGs
are available offline in Samples.bundle and Tools/Corpus/Fixtures. These
scripts are separate from the Swift package and the visual reference tools.

Start in a clean fork checkout. Use an existing checkout of the desired
baseline or create a disposable local clone. A baseline checkout does not
need these scripts. Keep both checkouts unchanged through the comparison.

```sh
out=$(mktemp -d)
git clone --local --no-checkout . "$out/old"
git -C "$out/old" checkout --detach 0.31.0
Tools/Benchmark/build.sh "$out/old" "$out/base"
Tools/Benchmark/build.sh . "$out/head"
python3 -B Tools/Benchmark/compare.py "$out/results.json" \
  --base "$out/base" --base-revision "$(git -C "$out/old" rev-parse HEAD)" \
  --head "$out/head" --head-revision "$(git rev-parse HEAD)"
python3 -B Tools/Benchmark/compare.py "$out/results.json"
```

The last command prints the table again without running any clients.
The runner refuses to overwrite results or compare a file to itself. It
rejects inconsistent dimensions, missing samples and invalid timings.
Before printing any rows, replay checks each launch and repetition and
matches the client source and twelve SVGs to their recorded SHA-256 hashes.
Use the checkout containing the matching client and fixtures for older
results. Run `python3 -B Tools/Benchmark/test_compare.py` to check the
saved measurements and damaged controls offline.

Allow the machine to settle before measuring and pause other builds, tests
and image comparisons. For a quick smoke test use `--launches 1 --repeats 2`
and a separate result path. Keep the raw JSON for a real comparison.

## Reading the table

All cells show baseline → candidate. Timings are milliseconds. By default
the driver runs one process at a time, alternating the launch order over
three pairs per input. Each process reads the file once before timing. It
then repeats the following operations sixteen times in separate autorelease
pools.

1. Construct a new `SVG(data:)` from the same in-memory bytes.
2. Draw into a fresh premultiplied sRGB bitmap of 1,024 pixels on its longer
   side. This includes bitmap allocation, the coordinate transform and
   obtaining an image from the context.
3. Draw the same parsed document again into a fresh bitmap.
4. Export the document at its natural size with `pdfData()`.

The first column reports the median of the first parse plus first draw in
each fresh client. It excludes process startup and file I/O. Warm columns
report medians of the remaining iterations pooled across launches. Peak MiB
is the median process high-water mark from `getrusage`, including the Swift
runtime, Core Graphics, font caches, parsing, drawing and PDF creation.
Memory shared between processes and operating-system caches can affect it.
Treat small timing differences as noise unless they repeat under similar load.

This exercises the public APIs shared with 0.31.0. A faster operation can
reflect missing content. Review changes alongside the [visual comparisons](../Corpus/README.md)
and the feature checks for individual labels, colors and geometry. The host
application's content cache, document layout, working set and checked draw
policy require separate measurements.
