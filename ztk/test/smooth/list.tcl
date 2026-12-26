# The interactions of the app, each as a person does it. One line is one row of the
# sheet:
#
#     act NAME {WORDS} {BEFORE} {DO} ?MS? ?CHART?
#
# BEFORE brings the app to the start of the interaction and is not recorded. DO is
# the interaction. MS is how long the recorder looks after DO, 900 with no word.
# CHART is a list of patterns for the parts that show a number of the chart or of the
# boat: they change with it and are not judged in this interaction.
# `press WORDS` puts a finger on the control with these words, `gone` closes what
# is open, and `inpage N` is the control number N of the open page.

act bar-open      {The bar opens: a finger on the three lines}            { gone } { press .bar.turn }
act bar-close     {The bar closes: a finger on the cross}                 { gone; press .bar.turn; wait 700 } { press .bar.turn }
act settings-open {The page Settings opens from the bar}                  { gone; press .bar.turn; wait 700 } { press Settings }
act settings-close {The page Settings closes}                             { gone; page::open Settings; wait 800 } { page::close }
act charts-open   {The page Charts opens from the bar}                    { gone; press .bar.turn; wait 700 } { press Charts }
act boat-open     {The page Boat data opens from the bar}                 { gone; press .bar.turn; wait 700 } { press {Boat data} }
act more-open     {The page More opens from the bar}                      { gone; press .bar.turn; wait 700 } { press More }
act page-to-page  {From Settings to Charts with one page open}            { gone; page::open Settings; wait 800 } { page::open Charts }
act night         {Night: the colors change, and no part moves}           { gone; press .bar.turn; wait 700; offers Night Day } { press Night }
act day           {Day again}                                             { gone; press .bar.turn; wait 700; offers Day Night } { press Day }
act zoom-in       {Plus: the chart comes nearer, and no part moves}       { gone; press .bar.turn; wait 700 } { press .zoom.in } 900 .scale*
act north         {A finger on the compass}                               { gone } { press .compass } 900 .scale*
act alarm-ok      {An alarm is answered with OK}                          { gone; alarm 8000 } { press OK } 900 {.scale* .follow*}

act zoom-out      {Minus: the chart goes away, and no part moves}         { gone; press .bar.turn; wait 700 } { press .zoom.out } 900 .scale*
act place-format  {A finger on the place of the boat}                     { gone } { press .bar.numbers.fix.value } 900 {.scale* .follow*}
act cross-close   {The cross of a page closes it}                         { gone; page::open Settings; wait 800 } { press .page.top.close }
act settings-row  {The first row of Settings opens its page}              { gone; page::open Settings; wait 800 } { press [inpage 1] }
act waters-open   {Charts from NOAA opens from the page Charts}           { gone; page::open Charts; wait 800 } { page::open Waters }
act ships-open    {The page Ships opens with nothing open}                { gone } { page::open Ships }
act ships-step    {More on a number of Ships: the number changes}         { gone; page::open Ships; wait 800 } { press [inpage 3] }
act alarms-open   {The page Alarms opens with nothing open}               { gone } { page::open Alarms }
act alarms-switch {A switch on the page Alarms}                           { gone; page::open Alarms; wait 800 } { press [inpage 5] }
act more-row      {The first row of More opens its page}                  { gone; page::open More; wait 800 } { press [inpage 1] }
act plugins-open  {The page Plugins opens with nothing open}              { gone } { page::open Plugins }
act plugin-one    {A plugin opens from the list}                          { gone; page::open Plugins; wait 800 } { press [inpage 1] }
act about-open    {The page About opens with nothing open}                { gone } { page::open About }
act boat-add      {Add connection opens its page}                         { gone; page::open "Boat data"; wait 800 } { press {Add connection} }

# The report of the place under the cross. The finger moves the chart first, so that
# the chart lets the boat go and the cross is there. These come last, as the chart
# stays where the finger left it. The text of the position changes as the boat sails on.
act report-open   {A finger on the cross opens its report}                { gone; aside } { finger {*}[hud::Middle] } 1700 .bar.numbers.fix*
act report-close  {The report closes}                                     { gone; aside; finger {*}[hud::Middle]; wait 1700 } { pick::close } 900 .bar.numbers.fix*
