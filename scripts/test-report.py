#!/usr/bin/env python3
"""Summarise a `swift test` run as Markdown (for $GITHUB_STEP_SUMMARY).

Usage:
  scripts/test-report.py --log build/test-log.txt [--xml build/test-results.xml]
                         [--coverage <codecov.json>] [--out <file>]

Sources, in the order they are read:
  --log       Console output of `swift test`. XCTest on the Swift 6.4 toolchain writes
              no XUnit XML, so per-test results come from its "Test Case ... passed/failed"
              lines and the "Executed N tests" totals.
  --xml       XUnit XML from `--xunit-output` (Swift Testing results land here; optional,
              ignored when absent or empty).
  --coverage  Coverage JSON from `swift test --enable-code-coverage` (line/function/region %).

This script only reports. It always exits 0; the test step itself decides pass or fail.
Run it locally after `swift test` in ToqueKit, with the same flags as CI, to reproduce the summary.
"""
import argparse
import json
import os
import re
import sys
import xml.etree.ElementTree as ET

XCTEST_CASE = re.compile(r"^Test Case '-\[(.+?)\]' (passed|failed|skipped)")
XCTEST_TOTAL = re.compile(
    r"Test Suite 'All tests'.*?\n\s*Executed (\d+) tests?, with (\d+) failures?.*? in ([\d.]+) \(")
SWIFT_TESTING_FAIL = re.compile(r'✘ Test "?([^"\n]+?)"? (?:failed|recorded)')


def parse_log(path):
    if not path or not os.path.exists(path):
        return None
    text = open(path, encoding="utf-8", errors="replace").read()
    cases, failed = 0, []
    for line in text.splitlines():
        m = XCTEST_CASE.match(line)
        if m:
            cases += 1
            if m.group(2) == "failed":
                failed.append(m.group(1))
    for m in SWIFT_TESTING_FAIL.finditer(text):
        failed.append("(Swift Testing) " + m.group(1))
    totals = XCTEST_TOTAL.findall(text)
    run, duration = (cases, 0.0)
    if totals:
        run_total, _, dur = totals[-1]
        run, duration = int(run_total), float(dur)
    return {"tests": run, "failed": failed, "duration": duration, "found": True}


def parse_xml(path):
    if not path or not os.path.exists(path) or os.path.getsize(path) == 0:
        return None
    root = ET.parse(path).getroot()
    tests, failed, duration = 0, [], 0.0
    for case in root.iter("testcase"):
        tests += 1
        duration += float(case.get("time", "0") or 0)
        if case.find("failure") is not None or case.find("error") is not None:
            failed.append(f'{case.get("classname", "")}.{case.get("name", "")}'.strip("."))
    return {"tests": tests, "failed": failed, "duration": duration}


def parse_coverage(path):
    if not path or not os.path.exists(path):
        return None
    data = json.load(open(path, encoding="utf-8"))
    totals = data["data"][0]["totals"]
    return {k: totals[k] for k in ("lines", "functions", "regions") if k in totals}


def main():
    ap = argparse.ArgumentParser()
    ap.add_argument("--log")
    ap.add_argument("--xml")
    ap.add_argument("--coverage")
    ap.add_argument("--out")
    args = ap.parse_args()

    log = parse_log(args.log)
    xml = parse_xml(args.xml)
    cov = parse_coverage(args.coverage)

    tests = (log["tests"] if log else 0) + (xml["tests"] if xml else 0)
    failed = (log["failed"] if log else []) + (xml["failed"] if xml else [])
    duration = (log["duration"] if log else 0.0) + (xml["duration"] if xml else 0.0)

    out = ["## ToqueKit tests", ""]
    if log is None and xml is None:
        out += ["> No test output was found (the test step probably failed before running tests).", ""]
    out += [
        "| | |", "|---|---|",
        f"| Tests | {tests} |",
        f"| Failures | {len(failed)} |",
        f"| Duration | {duration:.2f} s |",
        "",
    ]
    if failed:
        out += ["### Failing tests", ""] + [f"- `{name}`" for name in failed] + [""]
    else:
        out += ["All tests passed.", ""]

    out += ["## Line coverage (report only, not a gate)", ""]
    if cov:
        out += ["| Metric | Covered | Total | % |", "|---|---|---|---|"]
        for key in ("lines", "functions", "regions"):
            if key in cov:
                c = cov[key]
                out.append(f"| {key.capitalize()} | {c['covered']} | {c['count']} | {c['percent']:.2f} |")
        out.append("")
    else:
        out += ["Coverage JSON not found.", ""]

    text = "\n".join(out) + "\n"
    if args.out:
        with open(args.out, "a", encoding="utf-8") as fh:
            fh.write(text)
    else:
        sys.stdout.write(text)


if __name__ == "__main__":
    main()
