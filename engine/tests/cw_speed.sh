#!/bin/sh
# Copyright (C) 2026 MihajloPi and SignalQuest contributors
# SPDX-License-Identifier: GPL-3.0-or-later
# cw_speed.sh <cw_speed binary>: speeds and noise levels, a few at a time
xargs -P 4 -L 1 "$1" <<'L'
5 18
10 18
13 30
18 18
20 18 0.3
25 18
30 18
35 18
38 18
40 30
50 50
20 18 0.05 0
28 18 0.2 0
15 18 0.05 1 28
30 18 0.05 1 12
26 18 0.05 1 0 0.003
26 18 0.02 1 0 0.0003
18 18 0.8 1 0 0.3 0
18 18 0.5 1 0 0.3 45
12 18 0.5 1 0 0.3 -45
30 18 0.3 1 0 0.3 30
0 18
0 18 0.05 1 0 0.0003
0 18 0.001
0 30 1
L
