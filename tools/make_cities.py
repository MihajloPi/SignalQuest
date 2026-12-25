#!/usr/bin/env python3
# Copyright (C) 2026 MihajloPi and SignalQuest contributors
# SPDX-License-Identifier: GPL-3.0-or-later
"""Makes app/assets/cities.tsv from GeoNames.

usage: make_cities.py cities15000.zip ../app/assets/cities.tsv
Get the archive from https://download.geonames.org/export/dump/
"""
import sys
import unicodedata
import zipfile

# City districts and former places.
SKIPPED = ('PPLX', 'PPLH', 'PPLQ', 'PPLW')
QUOTES = {0x2019: 39, 0x2018: 39, 0x60: 39, 0x2013: 45}

archive, output = sys.argv[1:3]
rows = []
for line in zipfile.ZipFile(archive).read('cities15000.txt').decode().splitlines():
    fields = line.split('\t')
    name = unicodedata.normalize('NFKD', fields[2].translate(QUOTES))
    name = name.encode('ascii', 'ignore').decode().strip()
    if name and fields[7] not in SKIPPED:
        rows.append(f'{name}\t{float(fields[4]):.3f}\t{float(fields[5]):.3f}')
with open(output, 'w', encoding='ascii') as f:
    f.write('\n'.join(sorted(rows)) + '\n')
