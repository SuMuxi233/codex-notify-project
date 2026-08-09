import argparse
import math
import struct
import sys
import time
import wave


def main() -> int:
    parser = argparse.ArgumentParser()
    parser.add_argument("--output", required=True)
    parser.add_argument("--voice")
    parser.add_argument("--rate")
    parser.add_argument("--volume")
    parser.add_argument("--pitch")
    args = parser.parse_args()

    sys.stdin.read()
    time.sleep(0.75)

    sample_rate = 8000
    duration_seconds = 1.0
    frame_count = int(sample_rate * duration_seconds)
    frames = bytearray()
    for index in range(frame_count):
        sample = int(9000 * math.sin(2 * math.pi * 440 * index / sample_rate))
        frames.extend(struct.pack("<h", sample))

    with wave.open(args.output, "wb") as output:
        output.setnchannels(1)
        output.setsampwidth(2)
        output.setframerate(sample_rate)
        output.writeframes(frames)
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
