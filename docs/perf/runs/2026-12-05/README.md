# Baseline 2026-12-05

Commit e907500, macOS 27.2.1,
Apple M1 Pro, 16 GB,
5000 notes, 5 runs, 2026-12-05 12:10.

5 runs. Times are the median over the runs.

- Launch to an empty window: 454 ms
- Launch to the vault open and quiet: 2350 ms (budget 500 ms)
- At rest: main thread busy 0.0%, process CPU 0.1% of a core (budget ~0%)
- Memory at launch: 87 MB
- Memory at vault open: 123 MB
- Memory at every base and view: 161 MB
- Memory at end: 159 MB

| Step | Count | Median | 95th percentile | Worst | Budget (95th) | |
|---|---|---|---|---|---|---|
| Open a base, first time | 10 | 59.0 ms | 99.3 ms | 109.9 ms | 50 ms | x2.0 |
| Open a base again | 10 | 47.4 ms | 63.8 ms | 66.9 ms | 50 ms | x1.3 |
| Switch views | 80 | 33.1 ms | 73.1 ms | 85.9 ms | 50 ms | x1.5 |
| Scroll a step | 120 | 13.8 ms | 31.1 ms | 45.0 ms | 16 ms | x1.9 |
| Open a note | 10 | 75.0 ms | 245.5 ms | 648.7 ms | 50 ms | x4.9 |
| Close a note | 10 | 36.7 ms | 77.9 ms | 124.4 ms |  |  |
| Go Home | 2 | 39.7 ms | 39.7 ms | 49.6 ms | 50 ms | ok |
| Go back to the base just left | 4 | 33.0 ms | 51.5 ms | 63.2 ms | 50 ms | x1.0 |
| Go back to the view just left | 4 | 22.9 ms | 26.1 ms | 29.8 ms | 50 ms | ok |
| Go Home from a base | 4 | 34.2 ms | 39.5 ms | 42.2 ms |  |  |
| Go back to the base from Home | 4 | 48.6 ms | 52.6 ms | 65.2 ms |  |  |
| Open the next note | 4 | 37.7 ms | 40.5 ms | 51.9 ms | 50 ms | ok |
| Open a note again | 4 | 69.3 ms | 76.6 ms | 99.6 ms | 50 ms | x1.5 |
| Close it again | 4 | 19.8 ms | 32.5 ms | 104.4 ms |  |  |
| Open a long note | 1 | 201.3 ms | 201.3 ms | 224.0 ms | 100 ms | x2.0 |
| Type a key in it | 20 | 34.6 ms | 40.8 ms | 54.1 ms | 8 ms | x5.1 |
| Search, first time | 5 | 6.8 ms | 10.5 ms | 13.2 ms | 50 ms | ok |
| Search again | 5 | 7.0 ms | 8.8 ms | 8.9 ms | 50 ms | ok |
