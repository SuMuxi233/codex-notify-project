import argparse
import asyncio
import sys

import edge_tts


async def synthesize(args: argparse.Namespace) -> None:
    text = args.text if args.text else sys.stdin.read()
    if not text.strip():
        raise SystemExit("没有收到要朗读的文本")

    communicate = edge_tts.Communicate(
        text,
        args.voice,
        rate=args.rate,
        volume=args.volume,
        pitch=args.pitch,
    )
    await communicate.save(args.output)


def main() -> None:
    parser = argparse.ArgumentParser(description="Generate speech with Microsoft Edge Neural TTS.")
    parser.add_argument("--voice", required=True)
    parser.add_argument("--output", required=True)
    parser.add_argument("--rate", default="+0%")
    parser.add_argument("--volume", default="+0%")
    parser.add_argument("--pitch", default="+0Hz")
    parser.add_argument("--text", default="")
    asyncio.run(synthesize(parser.parse_args()))


if __name__ == "__main__":
    main()
