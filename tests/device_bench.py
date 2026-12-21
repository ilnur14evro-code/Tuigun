"""Run from a checkout: python tests/device_bench.py > device.json"""
import json, platform, subprocess, time, resource, statistics, math, sys
from pathlib import Path

def main():
    root = Path(__file__).resolve().parents[1]
    samples = []
    for index in range(21):
        start = time.monotonic()
        result = subprocess.run(['bash','run.sh','benchmark'], cwd=root,
                                stdout=subprocess.PIPE, text=True, timeout=180)
        elapsed = time.monotonic()-start
        result.check_returncode()
        samples.append(dict(seconds=elapsed, output=result.stdout))
        print(index+1, file=sys.stderr)
    warm = sorted(s['seconds'] for s in samples[1:])
    print(json.dumps(dict(machine=platform.machine(), kernel=platform.release(),
        first=samples[0], warm=samples[1:], wall_p50_s=statistics.median(warm),
        wall_p95_s=warm[math.ceil(.95*len(warm))-1],
        max_child_rss_native_units=resource.getrusage(resource.RUSAGE_CHILDREN).ru_maxrss),
        ensure_ascii=False, indent=2))

if __name__ == '__main__':
    main()
