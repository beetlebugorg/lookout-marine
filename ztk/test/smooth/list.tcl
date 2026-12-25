# The interactions of the app, each as a person does it. One line is one row of the
# sheet:
#
#     act NAME {WORDS} {BEFORE} {DO} ?MS? ?CHART?
#
# BEFORE brings the app to the start of the interaction and is not recorded. DO is
# the interaction. MS is how long the recorder looks after DO, 900 with no word.
# CHART is a pattern for the parts that show a number of the chart: they change with
# the chart and are not judged in this interaction.
# `press WORDS` puts a finger on the control with these words, and `gone` closes
# what is open.

act bar-open      {The bar opens: a finger on the three lines}            { gone } { press .bar.turn }
act bar-close     {The bar closes: a finger on the cross}                 { gone; press .bar.turn; wait 700 } { press .bar.turn }
act settings-open {The page Settings opens from the bar}                  { gone; press .bar.turn; wait 700 } { press Settings }
act settings-close {The page Settings closes}                             { gone; page::open Settings; wait 800 } { page::close }
act charts-open   {The page Charts opens from the bar}                    { gone; press .bar.turn; wait 700 } { press Charts }
act boat-open     {The page Boat data opens from the bar}                 { gone; press .bar.turn; wait 700 } { press {Boat data} }
act more-open     {The page More opens from the bar}                      { gone; press .bar.turn; wait 700 } { press More }
act page-to-page  {From Settings to Charts with one page open}            { gone; page::open Settings; wait 800 } { page::open Charts }
act night         {Night: the colors change, and no part moves}           { gone; press .bar.turn; wait 700 } { press Night }
act day           {Day again}                                             { } { press Day } 
act zoom-in       {Plus: the chart comes nearer, and no part moves}       { gone; press .bar.turn; wait 700 } { press .zoom.in } 900 .scale*
act north         {A finger on the compass}                               { gone } { press .compass }
act alarm-ok      {An alarm is answered with OK}                          { gone; alarm 8000 } { press OK }
