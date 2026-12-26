"""Convert a PoE2 trade filter object to a shareable long URL or decode one offline."""
import argparse
import base64
import binascii
import gzip
import io
import json
import sys
import zlib
from pathlib import Path
from urllib.parse import quote, urlsplit

ROOT = "https://www.pathofexile.com/trade2/search/poe2/"
LIMIT = 1024 * 1024


def validate(filters):
    if not isinstance(filters, dict) or "query" in filters or not any(
        k in filters for k in ("status", "stats", "filters", "name", "type", "term")
    ):
        raise ValueError("Expected a filter object without the API query wrapper")
    return filters


def encode(league, filters):
    if not league.strip():
        raise ValueError("Supply a league")
    raw = json.dumps(validate(filters), ensure_ascii=False, separators=(",", ":"), allow_nan=False).encode()
    if len(raw) > LIMIT:
        raise ValueError("Filter object too large")
    token = base64.urlsafe_b64encode(gzip.compress(raw, mtime=0)).rstrip(b"=").decode()
    return ROOT + quote(league, safe="") + "/" + token


def decode(url):
    if not url.startswith(ROOT):
        raise ValueError("Expected a PoE2 trade URL")
    path = urlsplit(url).path.rstrip("/").split("/")
    if len(path) != 6 or not path[-2]:
        raise ValueError("Missing league or search token")
    token = path[-1]
    if len(token) > 2 * LIMIT or not token.startswith("H4sI"):
        raise ValueError("Expected a long gzip search URL. Short search IDs are server-side")
    blob = base64.b64decode(token + "=" * (-len(token) % 4), altchars=b"-_", validate=True)
    with gzip.GzipFile(fileobj=io.BytesIO(blob)) as stream:
        raw = stream.read(LIMIT + 1)
    if len(raw) > LIMIT:
        raise ValueError("Filter object too large")
    return validate(json.loads(raw))


if __name__ == "__main__":
    parser = argparse.ArgumentParser(description=__doc__)
    mode = parser.add_mutually_exclusive_group(required=True)
    mode.add_argument("--decode", metavar="URL")
    mode.add_argument("--league")
    parser.add_argument("file", nargs="?", help="UTF-8 filter JSON, defaults to stdin")
    args = parser.parse_args()
    try:
        if args.decode:
            if args.file:
                parser.error("Do not pass a filter file with --decode")
            print(json.dumps(decode(args.decode), indent=2, allow_nan=False))
        else:
            raw = Path(args.file).read_bytes() if args.file else sys.stdin.buffer.read()
            print(encode(args.league, json.loads(raw)))
    except (ValueError, OSError, EOFError, binascii.Error, zlib.error) as exc:
        parser.error(str(exc))
