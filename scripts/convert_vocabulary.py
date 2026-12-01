#!/usr/bin/env python3
"""Convert ORB-SLAM3's ORBvoc.txt into the compact ORBVOCB1 binary format.

The binary format is read by TemplatedVocabulary::loadFromBinaryFile() (see
ThirdParty/ORB_SLAM3/Thirdparty/DBoW2/DBoW2/TemplatedVocabulary.h). Loading it on an
iPhone takes well under a second instead of several seconds for the text file.

Layout (little endian):
  char[8]  magic "ORBVOCB1"
  int32    k, L, scoring, weighting
  uint32   node count (excluding the root)
  per node: int32 parent, uint8 is_leaf, uint8[32] descriptor, float64 weight

Usage: convert_vocabulary.py ORBvoc.txt ORBvoc.bin
"""

import struct
import sys

DESCRIPTOR_BYTES = 32


def convert(src: str, dst: str) -> int:
    record = struct.Struct("<iB32sd")
    with open(src, "r", encoding="ascii") as f:
        header = f.readline().split()
        if len(header) != 4:
            raise ValueError("unexpected vocabulary header: %r" % header)
        k, depth, scoring, weighting = (int(v) for v in header)
        if not (0 < k <= 20 and 1 <= depth <= 10 and 0 <= scoring <= 5 and 0 <= weighting <= 3):
            raise ValueError("not an ORB-SLAM vocabulary text file")

        chunks = []
        count = 0
        for line in f:
            fields = line.split()
            if not fields:
                continue  # the upstream text loader turns a trailing blank line into a bogus node
            if len(fields) != 3 + DESCRIPTOR_BYTES:
                raise ValueError("line %d: expected %d fields, got %d" % (count + 2, 3 + DESCRIPTOR_BYTES, len(fields)))
            parent = int(fields[0])
            if parent < 0 or parent > count:
                raise ValueError("line %d: invalid parent id %d" % (count + 2, parent))
            is_leaf = 1 if int(fields[1]) > 0 else 0
            descriptor = bytes(int(v) for v in fields[2:2 + DESCRIPTOR_BYTES])
            weight = float(fields[-1])
            chunks.append(record.pack(parent, is_leaf, descriptor, weight))
            count += 1

    with open(dst, "wb") as out:
        out.write(b"ORBVOCB1")
        out.write(struct.pack("<iiiiI", k, depth, scoring, weighting, count))
        out.write(b"".join(chunks))
    return count


def main() -> int:
    if len(sys.argv) != 3:
        print(__doc__.strip().splitlines()[-1], file=sys.stderr)
        return 2
    nodes = convert(sys.argv[1], sys.argv[2])
    print("wrote %s (%d nodes)" % (sys.argv[2], nodes))
    return 0


if __name__ == "__main__":
    sys.exit(main())
