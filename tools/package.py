"""Build the portable Market Mule add-on and unsigned manifest."""

import argparse
from pathlib import Path
import subprocess
import sys
from tempfile import TemporaryDirectory


def main():
    root = Path(__file__).resolve().parents[1]
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--client", type=Path, default=root.parent / "hailstone-client")
    parser.add_argument("--out", type=Path, default=root / "dist")
    parser.add_argument("--version", default="0.1.5")
    args = parser.parse_args()
    packager = args.client / "tools" / "make_addon.py"
    if not packager.is_file():
        parser.error("Supply a Hailstone client checkout with --client.")

    with TemporaryDirectory(prefix="market-mule-") as temp:
        stage = Path(temp)
        for source in [root / "LICENSE", root / "init.lua", *(root / "lib").rglob("*.lua"),
                       *(root / "ui").rglob("*.lua")]:
            target = stage / source.relative_to(root)
            target.parent.mkdir(parents=True, exist_ok=True)
            target.write_bytes(source.read_bytes().replace(b"\r\n", b"\n"))
        subprocess.run([
            sys.executable, str(packager), "--kind", "script", "--name", "market-mule",
            "--version", args.version, "--min-client", "0.7.3-beta", "--autoload",
            "--caps", "read,commands,actions,ui", "--author", "Fryguy",
            "--required-tlos", "Window", "--suggested-tlos", "none",
            "--description", "Filter Trader satchels, compare Bazaar prices, review sales, "
                             "edit Barter Buy Lines and search market Activity.",
            "--notes", f"https://github.com/fryguy503/Hailstone-Market-Mule/releases/tag/v{args.version}",
            "--dir", str(stage), "--out", str(args.out),
        ], check=True)


if __name__ == "__main__":
    main()
