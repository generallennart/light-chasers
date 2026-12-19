# Shot contrast inside regions (vision r3 check)

Measured on the fight stills (1280x720): WCAG luminance ratio of the shot line
(95th percentile of the 5 rows on the line, x 300-900) and of the brightest
bolt/hit pixels (99.5th percentile) against the murk right beside them
(median of rows 5-12 px above and below the line).

| still | murk beside | trail | brightest |
|---|---|---|---|
| dust_fight (Q3) | 0.024 | 13.2:1 | 14.1:1 |
| ion_fight (Q8) | 0.028 | 12.8:1 | 13.5:1 |
| glowing_fight r3 (before) | 0.375 | 2.4:1 | 2.5:1 |
| glowing_fight_band (after) | 0.001 | 17.3:1 | 20.6:1 |

Fix: inside a glowing nebula the murk (fog shells, and the cloud, which now
draws before them) goes dark in a narrow band round each live shot (head to
tail, >= 6 px core) and, softer, round ships within sight. Hue and the 600 m
sight rule untouched.
