#!/usr/bin/env python3
"""Long-context recall check for a running llama.cpp server.

The script builds a long document with three unique codes near the start,
middle, and end, asks the model to return them, and reports the llama.cpp
prefill/decode timings. Use it before trusting a new context size for
unattended work.

Examples:
    python3 scripts/context_recall_test.py --tokens 32768
    python3 scripts/context_recall_test.py --tokens 98304 --runs 2
    python3 scripts/context_recall_test.py --tokens 131072 --timeout 1800
"""

from __future__ import annotations

import argparse
import json
import random
import sys
import time
import urllib.error
import urllib.request
from pathlib import Path

REPO_ROOT = Path(__file__).resolve().parent.parent

FILLER = (
    "The quick brown fox jumps over the lazy dog. "
    "Pack my box with five dozen liquor jugs. "
    "Sphinx of black quartz, judge my vow. "
)


def load_env() -> dict[str, str]:
    env: dict[str, str] = {}
    env_path = REPO_ROOT / ".env"
    if not env_path.exists():
        return env
    for raw in env_path.read_text(encoding="utf-8").splitlines():
        line = raw.strip()
        if not line or line.startswith("#") or "=" not in line:
            continue
        key, value = line.split("=", 1)
        value = value.strip()
        if len(value) >= 2 and value[0] == value[-1] and value[0] in "\"'":
            value = value[1:-1]
        env[key.strip()] = value
    return env


def post_json(url: str, payload: dict, timeout: float) -> dict:
    data = json.dumps(payload).encode("utf-8")
    request = urllib.request.Request(
        url,
        data=data,
        headers={"Content-Type": "application/json"},
        method="POST",
    )
    with urllib.request.urlopen(request, timeout=timeout) as response:
        return json.loads(response.read().decode("utf-8"))


def get_json(url: str, timeout: float) -> dict:
    with urllib.request.urlopen(url, timeout=timeout) as response:
        return json.loads(response.read().decode("utf-8"))


def count_tokens(base_url: str, text: str, timeout: float) -> int:
    try:
        result = post_json(base_url.rstrip("/") + "/tokenize", {"content": text}, timeout)
        tokens = result.get("tokens")
        if isinstance(tokens, list):
            return len(tokens)
    except (urllib.error.URLError, TimeoutError, json.JSONDecodeError, OSError):
        pass
    # Conservative fallback when the server has no /tokenize endpoint.
    return max(1, len(text) // 4)


def build_prompt(
    base_url: str,
    target_tokens: int,
    timeout: float,
    run_id: str,
) -> tuple[str, list[str]]:
    codes = [
        f"START-{run_id}",
        f"MIDDLE-{run_id}",
        f"END-{run_id}",
    ]
    prefix = (
        "You are given a long document. Three unique codes are planted in it: "
        "one near the START, one near the MIDDLE, and one near the END.\n"
        "Read the whole document and return only the three codes in the order "
        "START, MIDDLE, END, separated by commas.\n\n"
        "--- BEGIN DOCUMENT ---\n"
    )
    suffix = (
        "\n--- END DOCUMENT ---\n"
        "Return only the three codes in order, separated by commas.\n"
    )

    header_tokens = count_tokens(base_url, prefix + suffix, timeout)
    filler_tokens = max(1, count_tokens(base_url, FILLER, timeout))
    remaining = max(filler_tokens * 3, target_tokens - header_tokens)
    repeats = max(1, remaining // filler_tokens)
    third = max(1, repeats // 3)
    last = max(1, repeats - (2 * third))

    document = (
        FILLER * third
        + f"\nSTART CODE: {codes[0]}\n"
        + FILLER * third
        + f"\nMIDDLE CODE: {codes[1]}\n"
        + FILLER * last
        + f"\nEND CODE: {codes[2]}\n"
    )
    return prefix + document + suffix, codes


def main() -> int:
    env = load_env()
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument(
        "--base-url",
        default=f"http://127.0.0.1:{env.get('PORT_EXTERNAL', '8001')}",
        help="llama.cpp server root (default: from PORT_EXTERNAL or port 8001)",
    )
    parser.add_argument(
        "--model",
        default=env.get("MODEL_NAME_ALIAS") or env.get("MODEL_NAME") or "",
        help="model id sent to the server (default: MODEL_NAME_ALIAS)",
    )
    parser.add_argument(
        "--tokens",
        type=int,
        default=32768,
        help="target prompt tokens (default: 32768)",
    )
    parser.add_argument(
        "--n-predict",
        type=int,
        default=192,
        help="maximum generated tokens (default: 192)",
    )
    parser.add_argument(
        "--runs",
        type=int,
        default=1,
        help="number of independent runs (default: 1)",
    )
    parser.add_argument(
        "--timeout",
        type=float,
        default=1800,
        help="HTTP timeout in seconds (default: 1800)",
    )
    parser.add_argument(
        "--seed",
        type=int,
        default=0,
        help="random seed for run ids (default: 0)",
    )
    parser.add_argument(
        "--cache-prompt",
        action="store_true",
        help="allow llama.cpp prompt-cache reuse (default: cold prefill)",
    )
    args = parser.parse_args()

    base_url = args.base_url.rstrip("/")
    random.seed(args.seed)

    n_ctx = None
    try:
        props = get_json(base_url + "/props", args.timeout)
        n_ctx = (
            props.get("default_generation_settings", {}).get("n_ctx")
            or props.get("n_ctx")
        )
        if n_ctx:
            print(f"server n_ctx={n_ctx}")
    except (urllib.error.URLError, TimeoutError, json.JSONDecodeError, OSError) as exc:
        print(f"warning: could not read /props: {exc}", file=sys.stderr)

    if n_ctx and args.tokens + args.n_predict > int(n_ctx):
        print(
            f"error: target {args.tokens} + n_predict {args.n_predict} "
            f"exceeds server n_ctx {n_ctx}",
            file=sys.stderr,
        )
        return 2

    failures = 0
    for run in range(args.runs):
        run_id = f"{random.randrange(16**8):08x}"
        prompt, codes = build_prompt(base_url, args.tokens, args.timeout, run_id)
        actual_tokens = count_tokens(base_url, prompt, args.timeout)
        print(
            f"run {run + 1}/{args.runs}: target={args.tokens} "
            f"actual_prompt_tokens={actual_tokens}"
        )

        payload = {
            "prompt": prompt,
            "n_predict": args.n_predict,
            "temperature": 0,
            "cache_prompt": args.cache_prompt,
            "stream": False,
        }
        if args.model:
            payload["model"] = args.model

        started = time.time()
        try:
            result = post_json(base_url + "/completion", payload, args.timeout)
        except (urllib.error.URLError, TimeoutError, json.JSONDecodeError, OSError) as exc:
            failures += 1
            print(f"  error: {exc}", file=sys.stderr)
            continue
        elapsed = time.time() - started

        content = result.get("content", "")
        timings = result.get("timings", {})
        found = [code for code in codes if code in content]
        passed = len(found) == len(codes)
        if not passed:
            failures += 1

        print(
            f"  pass={passed} found={len(found)}/{len(codes)} "
            f"elapsed={elapsed:.1f}s "
            f"prefill={timings.get('prompt_per_second', 0):.1f} tok/s "
            f"decode={timings.get('predicted_per_second', 0):.1f} tok/s "
            f"predicted_n={timings.get('predicted_n', 0)}"
        )
        if not passed:
            print(f"  expected={codes}")
            print(f"  response={content[:500]!r}")

    return 0 if failures == 0 else 1


if __name__ == "__main__":
    raise SystemExit(main())
