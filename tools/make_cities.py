#!/usr/bin/env python3
# Copyright (C) 2026 MihajloPi and SignalQuest contributors
# SPDX-License-Identifier: GPL-3.0-or-later
"""Makes app/assets/cities.tsv from GeoNames.

Get cities15000.zip from https://download.geonames.org/export/dump/

Typical usage, from the top folder:

  tools/make_cities.py cities15000.zip app/assets/cities.tsv
"""

import argparse
import unicodedata
import zipfile

# City districts and former places.
_SKIPPED_FEATURES = ('PPLX', 'PPLH', 'PPLQ', 'PPLW')

# Typographic quotes and dashes, and the ASCII characters to use for them.
_PLAIN_CHARACTERS = {0x2019: 39, 0x2018: 39, 0x60: 39, 0x2013: 45}


def to_ascii(name: str) -> str:
    """Returns the name without accents and other special characters."""
    decomposed = unicodedata.normalize('NFKD',
                                       name.translate(_PLAIN_CHARACTERS))
    return decomposed.encode('ascii', 'ignore').decode().strip()


def read_cities(archive_path: str) -> list[str]:
    """Reads the cities of a GeoNames archive.

    Args:
        archive_path: Path of cities15000.zip.

    Returns:
        A sorted line for each city: name, latitude and longitude, separated by
        tabs.
    """
    with zipfile.ZipFile(archive_path) as archive:
        text = archive.read('cities15000.txt').decode()
    rows = []
    for line in text.splitlines():
        fields = line.split('\t')
        name = to_ascii(fields[2])
        if name and fields[7] not in _SKIPPED_FEATURES:
            latitude, longitude = float(fields[4]), float(fields[5])
            rows.append(f'{name}\t{latitude:.3f}\t{longitude:.3f}')
    return sorted(rows)


def main() -> None:
    parser = argparse.ArgumentParser(description=__doc__.splitlines()[0])
    parser.add_argument('archive', help='cities15000.zip of GeoNames')
    parser.add_argument('output', help='the file to write')
    args = parser.parse_args()

    with open(args.output, 'w', encoding='ascii') as output:
        output.write('\n'.join(read_cities(args.archive)) + '\n')


if __name__ == '__main__':
    main()
