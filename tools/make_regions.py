#!/usr/bin/env python3
# Copyright (C) 2026 MihajloPi and SignalQuest contributors
# SPDX-License-Identifier: GPL-3.0-or-later
"""Makes app/assets/regions.txt and app/assets/places.bin from GeoNames.

usage: make_regions.py <folder with the files below> ../app/assets
Get cities500.zip, countryInfo.txt, admin1CodesASCII.txt and admin2Codes.txt
from https://download.geonames.org/export/dump/

regions.txt has a line "country, state, county" for every region, separated by
tabs. places.bin has 6 bytes for every place, from south to north: latitude and
longitude as int16 (32767 is 90 and 180 degrees) and the line of its region as
uint16, all little endian.
"""
import pathlib
import re
import struct
import sys
import unicodedata
import zipfile

# Former places.
SKIPPED = ('PPLH', 'PPLQ', 'PPLW', 'PPLCH')
QUOTES = {0x2019: 39, 0x2018: 39, 0x60: 39, 0x2013: 45}

# Radio amateurs use the postal codes of these countries. GeoNames has them for
# the United States, and its own numbers for the others.
POSTAL = {
    'CA': {'01': 'AB', '02': 'BC', '03': 'MB', '04': 'NB', '05': 'NL',
           '07': 'NS', '08': 'ON', '09': 'PE', '10': 'QC', '11': 'SK',
           '12': 'YT', '13': 'NT', '14': 'NU'},
    'AU': {'01': 'ACT', '02': 'NSW', '03': 'NT', '04': 'QLD', '05': 'SA',
           '06': 'TAS', '07': 'VIC', '08': 'WA'},
}


def plain(name):
    name = unicodedata.normalize('NFKD', name.translate(QUOTES))
    return name.encode('ascii', 'ignore').decode().strip()


def main():
    source, output = map(pathlib.Path, sys.argv[1:3])

    def table(name, key, value):
        lines = (source / name).read_text(encoding='utf-8').splitlines()
        rows = [l.split('\t') for l in lines if l and not l.startswith('#')]
        return {row[key]: plain(row[value]) for row in rows}

    countries = table('countryInfo.txt', 0, 4)
    states = table('admin1CodesASCII.txt', 0, 2)
    counties = table('admin2Codes.txt', 0, 2)

    def region(country, admin1, admin2):
        state = states.get(f'{country}.{admin1}', '')
        if country == 'US' and state:
            state = admin1
        state = POSTAL.get(country, {}).get(admin1, state)
        county = counties.get(f'{country}.{admin1}.{admin2}', '')
        if country == 'US':
            county = re.sub(' (County|Parish)$', '', county)
        return '\t'.join((countries.get(country, ''), state, county))

    places = []
    archive = zipfile.ZipFile(source / 'cities500.zip')
    for line in archive.read('cities500.txt').decode().splitlines():
        f = line.split('\t')
        if f[7] not in SKIPPED:
            places.append((round(float(f[4]) / 90 * 32767),
                           round(float(f[5]) / 180 * 32767),
                           region(f[8], f[10], f[11])))
    regions = sorted({p[2] for p in places})
    if len(regions) > 65536:
        sys.exit('Too many regions for uint16')
    number = {r: i for i, r in enumerate(regions)}
    (output / 'regions.txt').write_text('\n'.join(regions) + '\n',
                                        encoding='ascii')
    (output / 'places.bin').write_bytes(b''.join(
        struct.pack('<hhH', lat, lon, number[r])
        for lat, lon, r in sorted(places)))
    print(len(places), 'places in', len(regions), 'regions')


main()
