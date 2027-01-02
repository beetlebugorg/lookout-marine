# The page Charts, for idea B. The words are those of Marlowe in posts 25557 and 25637. All numbers are examples.

screen Charts
  state "Planned. Not in Lookout yet."
  look  look.spec
  for   "This page shows the charts on this device, and one button downloads all NOAA charts. It opens from Settings. The arrow goes back there, and the X or Escape closes the page."

# An inset is what the device takes at the edge of its screen: top, right, foot, left.
# The numbers are examples: the app asks the device for them.
size desktop         1280 800   mouse   "A window on a computer"
size tablet          820 1180   finger  "iPad": inset 24 0 20 0, round 18, clock, device tablet
size phone           402 874    finger  "iPhone with an island": inset 62 0 34 0, notch 138 14 126 37, round 55, clock, device island
size phone-notch     390 844    finger  "iPhone with a notch": like phone, inset 47 0 34 0, notch 114 0 162 33, round 47, clock, device notch
size phone-plain     375 667    finger  "iPhone with a home button": like phone, inset 20 0 0 0, clock, device none
size android         412 915    finger  "Android with a hole, and gestures": like phone, inset 48 0 24 0, notch 195 13 22 22, round 36, clock, device hole
size android-corner  360 780    finger  "Android with a hole in the corner, and three buttons": like phone, inset 36 0 48 0, notch 19 7 22 22, round 36, clock, device hole buttons
size phone-side      874 402    finger  "iPhone with an island, on its side": like tablet, inset 0 62 21 62, notch 14 138 37 126, round 55, device island side
size android-side    915 412    finger  "Android with a hole, on its side": like tablet, inset 0 0 24 48, notch 13 195 22 22, round 36, device hole side
size plain-side      667 375    finger  "iPhone with a home button, on its side": like phone
size mac             1512 982   mouse   "MacBook with a notch, full screen": like desktop, inset 32 0 0 0, notch 663 0 186 32, round 10, device mac

bar top: at top
  button search: sign search, words "Go to a place", ink soft, text sub
  button less: sign minus, side center
  button scale: words "Harbor", more "1:25,000", side center
  button closer: sign plus, side center
  button north: sign north, side right
  button colors: sign day, words "Day", side right, only desktop
  button settings: sign settings, words "Settings", side right, state chosen, only desktop
  button settings-sign: sign settings, side right, state chosen, not desktop

# Only to show where the page ends. Its own file is boat-bar.spec.
bar boat: at foot
  button position: sign boat, words "38° 58.212' N  76° 27.978' W"
  button follow: sign boat, words "Follow", side right, state chosen, not phone
  button follow-sign: sign boat, side right, state chosen, only phone

page charts: between top boat, full phone, title "Charts", back
  card screen
  row shown: words "Now showing", value "Charts on this device", end next

  label noaa-name: words "Charts from NOAA", high, menu noaa-more, unless removed agree removing
  label noaa-plain: words "Charts from NOAA", high, when removed agree removing
  card noaa
  row count: words "118 charts", below "96 MB on this device. All up to date.", end check, endink go, when open pointer keys online ask-all menu
  row view: words "118 charts, 4 more on the way", below "Severn River", done 35, press stop-view "Stop", when view
  row loading: words "2,310 of 6,840 charts", below "0.6 of 1.9 GB", done 34, press stop-all "Stop", when loading menu-loading ask-remove-more
  row again: words "Downloading again: 40 of 118 charts", below "32 of 96 MB. Your old charts stay until the new ones are here.", done 33, press stop-again "Stop", when again
  row again-lost: words "No network: 40 of 118 charts downloaded again", below "The rest resumes when there is a network. Your old charts still work.", done 33, press stop-lost "Stop", when again-lost
  row again-stopped: words "Stopped: 40 of 118 charts downloaded again", below "Your other charts are the old ones, and still work.", press again-rest "Download the rest", when again-stopped
  row again-done: words "All 118 charts downloaded again", below "96 MB on this device.", end check, endink go, when again-done
  row again-missed: words "116 of 118 charts downloaded again", below "2 could not be downloaded. Your old ones are still here.", press again-try "Try again", when again-missed
  row stopped: words "Stopped", below "Your charts get no updates until you press Resume.", press go-on "Resume", when stopped stopped-old
  row none: words "No charts from NOAA", below "Lookout downloads none until you press Resume.", press go-on-none "Resume", when removed
  row agree: words "Get free charts from NOAA", below "They download for the places you view.", end next, when agree
  row paused: words "Paused", below "This network may cost money. Download now allows it until you close Lookout.", done 34, press now "Download now", when paused
  row full: words "This device is full", below "1.3 GB more is needed, and 0.2 GB is free. The download resumes when there is room.", done 34, end warning, endink warn, when full
  row offline: words "118 charts", below "No network. Your charts still work. Checked yesterday.", when offline
  row old: words "118 charts, 2 out of date", below "NOAA has newer ones. They download as soon as our server has them.", end clock, endink warn, when old
  row old-offline: words "118 charts, 2 out of date", below "NOAA has newer ones. They download when there is a network.", end clock, endink warn, when old-offline
  row old-stopped: words "118 charts, 2 out of date", below "96 MB on this device.", end clock, endink warn, when stopped-old
  row one-old: words "118 charts, 1 out of date", below "96 MB on this device.", end clock, endink warn, when missed
  row missed: words "South River", below "Its update could not be downloaded.", press again "Download again", when missed
  row here: words "118 charts", below "96 MB on this device.", when stopped week withdrawn
  row withdrawn: words "NOAA has withdrawn 1 chart", below "It can't be downloaded again. Its file stays, but Lookout does not show it.", when withdrawn
  row new: words "3 new charts today", below "Annapolis Harbor, Severn River, South River", end next, when open pointer keys online menu
  row checked: words "Checked at 09:12", below "Lookout checks once a day.", press check "Check now", then stop "Stop", when open pointer keys online missed ask-all menu again-stopped again-done again-missed withdrawn
  row week: words "Checked 9 days ago", below "NOAA may have newer charts.", press check-week "Check now", then stop-week "Stop", when week
  row everything: words "Download everything", below "All NOAA charts, 1.9 GB. You have 212 GB free.", press download "Download", when open pointer keys online menu missed view week again-stopped again-done again-missed withdrawn
  row ask-all: words "Download everything?", below "6,840 charts, 1.9 GB. You have 212 GB free. You can stop and resume later.", when ask-all
  answers all-answers: first yes-all "Download", second no-all "Not now", when ask-all
  row ask-remove: words "Remove all 118 charts?", below "This frees 96 MB, and stops new charts and updates. Your own charts stay.", when ask-remove
  row ask-remove-offline: words "Remove all 118 charts?", below "You have no network, so you can't download them again now. This frees 96 MB, and stops new charts and updates. Your own charts stay.", when ask-remove-offline
  row ask-remove-more: words "Remove all 2,310 charts?", below "This frees 0.6 GB, and stops the download and all updates. Your own charts stay.", when ask-remove-more
  answers remove-answers: first yes-remove "Remove", second no-remove "Keep them", when ask-remove ask-remove-offline ask-remove-more
  row removing: words "Removing 118 charts…", when removing
  row some-stay: words "2 charts could not be removed", below "They are still on this device. Downloads have stopped.", when some-stay
  answers stay-answers: first remove-rest "Try again", second go-on-stay "Resume", when some-stay
  row ask-again: words "Download all 118 charts again?", below "About 96 MB. Your old charts stay until the new ones are here.", when ask-again
  answers again-answers: first yes-again "Download", second no-again "Not now", when ask-again
  row again-offline: words "No network", below "Connect to a network to download your charts again.", press ok "OK", when ask-again-offline
  note by-themselves: words "Charts download automatically for the places you view.", unless stopped stopped-old removed agree removing some-stay

  label own-name: words "Your own charts"
  card own
  row folder: words "Chesapeake", below "1 chart, 2 MB", end next
  pair add: first file "Add a file", second folder-add "Add a folder"

  label online-name: words "Online charts"
  card online
  row source: words "Satellite picture", below "Not for navigation. Lookout does not check this chart.", end next, when online
  row add-online: words "Add an online chart", end next

# The menu of the three dots. Download all again is not there while all charts download.
menu noaa-menu: of noaa-more, when menu menu-loading
  row m-again: words "Download all again…", when menu
  row m-remove: words "Remove all NOAA charts…"

moment open        "On most days"
moment pointer     "The pointer is on a row"                 new pointer
moment keys        "A row is selected with the keyboard"             new focus
moment view        "Charts download for the place you view"
moment ask-all     "Download asks you to confirm"
moment loading     "While everything downloads"
moment paused      "Paused on a network that may cost money"
moment full        "The device is full"
moment stopped     "Stopped"
moment menu        "The menu beside Charts from NOAA is open"      noaa-more chosen
moment menu-loading "The same menu, while everything downloads"   noaa-more chosen
moment ask-again   "After a press on Download all again"
moment ask-again-offline "The same press, with no network"
moment again       "While all charts download again"
moment again-lost  "The network is lost in the middle of it"
moment again-stopped "After a press on Stop, in the middle of it"
moment again-done  "All charts are downloaded again"
moment again-missed "Some charts could not be downloaded again"
moment withdrawn   "NOAA has withdrawn a chart"
moment ask-remove  "Remove asks you to confirm"
moment ask-remove-more  "Remove asks you while everything downloads"
moment ask-remove-offline  "The same question, with no network"
moment removing    "While the charts are removed"
moment removed     "All NOAA charts are removed"
moment some-stay   "Some charts could not be removed"        remove-rest rest
moment stopped-old "Stopped, with charts out of date"
moment missed      "An update could not be downloaded"
moment offline     "No network"
moment old         "Charts that are out of date"
moment old-offline "Charts out of date, and no network"
moment week        "No check for 9 days"
moment agree       "Before the agreement with NOAA"
moment online      "With an online chart"

show open on desktop by day
show open on tablet phone by day
show open on phone by dusk
show menu on desktop phone by day
show open on tablet by night
devices open on phone phone-notch phone-plain android android-corner tablet phone-side android-side plain-side mac
compare noaa: pointer keys view ask-all loading paused full stopped stopped-old ask-remove-more removed missed offline old old-offline week agree on desktop
compare noaa: ask-remove ask-remove-offline removing some-stay ask-again ask-again-offline again again-lost again-stopped again-done again-missed withdrawn on desktop
compare online: online on desktop
draw charts on desktop
draw charts on phone
draw shown checked everything new on desktop
draw loading ask-all all-answers add on desktop
draw checked everything loading on phone
draw noaa-menu on desktop at menu
draw noaa-menu on phone at menu

table "The menu beside Charts from NOAA" "What" "What the app does"
  "When it is there" "While there is at least one chart from NOAA. Without one, the three dots are not there, and nothing else moves"
  "Download all again" "It is in the menu unless Lookout is already downloading all charts"
  "The question" "The menu closes, and the question replaces the rows of the card. Nothing happens before you answer"
  "Your old charts" "Each old chart stays until its new one is here"
  "Stop, while charts download again" "It ends only this download. New charts and updates still come. Download the rest is there after you close Lookout and open it again"
  "Remove all NOAA charts" "It also stops new charts and updates, so nothing comes back until you press Resume"
  "Without the agreement with NOAA" "Download all again shows the agreement first, and then the question"
  "The result" "It stays until you leave the page. Then the usual row is back"
  "With the keyboard" "Enter opens the menu, the arrow keys go through it, and Escape closes only the menu"
  "With one chart" "Remove this chart? and Download this chart again?"
