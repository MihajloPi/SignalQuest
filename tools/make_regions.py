#!/usr/bin/env python3
# Copyright (C) 2026 MihajloPi and SignalQuest contributors
# SPDX-License-Identifier: GPL-3.0-or-later
"""Makes app/assets/regions.txt and app/assets/places.bin from GeoNames.

Get cities500.zip, countryInfo.txt, admin1CodesASCII.txt and admin2Codes.txt
from https://download.geonames.org/export/dump/

regions.txt has a line "country, state, county" for every region, separated by
tabs. places.bin has 6 bytes for every place, from south to north: latitude and
longitude as int16 (32767 is 90 and 180 degrees) and the line of its region as
uint16, all little endian.

Typical usage, from the top folder:

  tools/make_regions.py <folder with the files above> app/assets
"""

import argparse
import pathlib
import re
import struct
import sys
import unicodedata
import zipfile

# Former places.
_SKIPPED_FEATURES = ('PPLH', 'PPLQ', 'PPLW', 'PPLCH')

# Typographic quotes and dashes, and the ASCII characters to use for them.
_PLAIN_CHARACTERS = {0x2019: 39, 0x2018: 39, 0x60: 39, 0x2013: 45}

# Radio amateurs use the postal codes of these countries. GeoNames has them for
# the United States, and its own numbers for the others.
_POSTAL_CODES = {
    'CA': {
        '01': 'AB',
        '02': 'BC',
        '03': 'MB',
        '04': 'NB',
        '05': 'NL',
        '07': 'NS',
        '08': 'ON',
        '09': 'PE',
        '10': 'QC',
        '11': 'SK',
        '12': 'YT',
        '13': 'NT',
        '14': 'NU',
    },
    'AU': {
        '01': 'ACT',
        '02': 'NSW',
        '03': 'NT',
        '04': 'QLD',
        '05': 'SA',
        '06': 'TAS',
        '07': 'VIC',
        '08': 'WA',
    },
}

# The largest int16, for the ends of the coordinates.
_COORDINATE_SCALE = 32767
# Regions are numbered with a uint16.
_MAX_REGIONS = 65536


def to_ascii(name: str) -> str:
    """Returns the name without accents and other special characters."""
    decomposed = unicodedata.normalize('NFKD',
                                       name.translate(_PLAIN_CHARACTERS))
    return decomposed.encode('ascii', 'ignore').decode().strip()


def read_names(path: pathlib.Path, name_column: int) -> dict[str, str]:
    """Reads a table of GeoNames.

    Args:
        path: A text file with columns separated by tabs. The first column is
            the code.
        name_column: Number of the column with the name.

    Returns:
        The names in ASCII, by their codes.
    """
    names = {}
    for line in path.read_text(encoding='utf-8').splitlines():
        if line and not line.startswith('#'):
            fields = line.split('\t')
            names[fields[0]] = to_ascii(fields[name_column])
    return names


class RegionNames:
    """Finds the names of regions from the codes of GeoNames."""

    def __init__(self, folder: pathlib.Path):
        """Reads the tables.

        Args:
            folder: Holds countryInfo.txt, admin1CodesASCII.txt and
                admin2Codes.txt.
        """
        self._countries = read_names(folder / 'countryInfo.txt', 4)
        self._states = read_names(folder / 'admin1CodesASCII.txt', 2)
        self._counties = read_names(folder / 'admin2Codes.txt', 2)

    def describe(self, country: str, admin1: str, admin2: str) -> str:
        """Returns "country, state, county", separated by tabs.

        Args:
            country: Code of the country, with two letters.
            admin1: Code of the state in the country.
            admin2: Code of the county in the state.
        """
        state = self._states.get(f'{country}.{admin1}', '')
        if country == 'US' and state:
            state = admin1
        state = _POSTAL_CODES.get(country, {}).get(admin1, state)
        county = self._counties.get(f'{country}.{admin1}.{admin2}', '')
        if country == 'US':
            county = re.sub(' (County|Parish)$', '', county)
        return '\t'.join((self._countries.get(country, ''), state, county))


def read_places(folder: pathlib.Path) -> list[tuple[int, int, str]]:
    """Reads the places with their regions.

    Args:
        folder: Holds the files named at the top.

    Returns:
        Latitude and longitude as in places.bin, and the region of each place,
        from south to north.
    """
    names = RegionNames(folder)
    with zipfile.ZipFile(folder / 'cities500.zip') as archive:
        text = archive.read('cities500.txt').decode()
    places = []
    for line in text.splitlines():
        fields = line.split('\t')
        if fields[7] in _SKIPPED_FEATURES:
            continue
        latitude = round(float(fields[4]) / 90 * _COORDINATE_SCALE)
        longitude = round(float(fields[5]) / 180 * _COORDINATE_SCALE)
        region = names.describe(fields[8], fields[10], fields[11])
        places.append((latitude, longitude, region))
    return sorted(places)


def main() -> None:
    parser = argparse.ArgumentParser(description=__doc__.splitlines()[0])
    parser.add_argument('source',
                        type=pathlib.Path,
                        help='folder with the files of GeoNames')
    parser.add_argument('output', type=pathlib.Path, help='folder to write to')
    args = parser.parse_args()

    places = read_places(args.source)
    regions = sorted({region for _, _, region in places})
    if len(regions) > _MAX_REGIONS:
        sys.exit('Too many regions for uint16')
    numbers = {region: number for number, region in enumerate(regions)}
    (args.output / 'regions.txt').write_text('\n'.join(regions) + '\n',
                                             encoding='ascii')
    (args.output / 'places.bin').write_bytes(b''.join(
        struct.pack('<hhH', latitude, longitude, numbers[region])
        for latitude, longitude, region in places))
    print(f'{len(places)} places in {len(regions)} regions')


if __name__ == '__main__':
    main()
