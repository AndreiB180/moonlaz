"""Prints the lines of cmd/differential, computed with laz-rs.

    python differential.py 5000 > rs.txt
    moon run --release cmd/differential 5000 > mbt.txt
    cmp rs.txt mbt.txt
"""

import sys

from cases import Case

for index in range(int(sys.argv[1])):
    print(Case(index).line())
