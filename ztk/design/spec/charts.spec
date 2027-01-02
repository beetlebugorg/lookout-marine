# The page Charts, for idea B. The words are those of Marlowe in post 25557. All numbers are examples.

screen Charts
  look  look.spec
  for   "It shows what is on this device, and one button gets everything. It opens from Settings. The arrow goes back there, and the cross or Escape closes it."

size desktop  1280 800   mouse
size tablet   820 1180   finger
size phone    390 720    finger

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
  row shown: words "On the screen", value "Charts on this device", end next

  label noaa-name: words "Charts from NOAA"
  card noaa
  row count: words "118 charts", below "96 MB on this device. All up to date.", end check, endink go, when open pointer keys online ask-all
  row view: words "118 charts, 4 more on the way", below "Severn River", done 35, press stop-view "Stop", when view
  row loading: words "2,310 of 6,840 charts", below "0.6 of 1.9 GB", done 34, press stop-all "Stop", when loading ask-remove-more
  row stopped: words "Stopped", below "Your charts get no updates until you press Go on.", press go-on "Go on", when stopped stopped-old
  row none: words "No charts from NOAA", below "Lookout downloads none until you press Go on.", press go-on-none "Go on", when removed
  row agree: words "Get free charts from NOAA", below "They come for the places that you look at.", end next, when agree
  row paused: words "Paused", below "This network may cost money. Lookout goes on with another one.", done 34, press now "Download now", when paused
  row full: words "This device is full", below "1.3 GB more is needed, and 0.2 GB is free. Lookout goes on when there is room.", done 34, end warning, endink warn, when full
  row offline: words "118 charts", below "No network. Your charts show as always. Checked yesterday.", when offline
  row old: words "118 charts, 2 out of date", below "NOAA has newer ones. They download as soon as our server has them.", end clock, endink warn, when old
  row old-offline: words "118 charts, 2 out of date", below "NOAA has newer ones. They download when there is a network.", end clock, endink warn, when old-offline
  row old-stopped: words "118 charts, 2 out of date", below "96 MB on this device.", end clock, endink warn, when stopped-old
  row one-old: words "118 charts, 1 out of date", below "96 MB on this device.", end clock, endink warn, when missed
  row missed: words "South River", below "Its update could not be downloaded.", press again "Download again", when missed
  row here: words "118 charts", below "96 MB on this device.", when stopped ask-remove week
  row new: words "3 new charts today", below "Annapolis Harbor, Severn River, South River", end next, when open pointer keys online
  row checked: words "Checked at 09:12", below "Lookout checks once a day.", press check "Check now", then stop "Stop", when open pointer keys online missed ask-all
  row week: words "Checked 9 days ago", below "NOAA may have newer charts.", press check-week "Check now", then stop-week "Stop", when week
  row everything: words "Download everything", below "All NOAA charts, 1.9 GB. You have 212 GB free.", press download "Download", when open pointer keys online missed view week
  row ask-all: words "Download everything?", below "6,840 charts, 1.9 GB. You have 212 GB free. You can stop, and go on later.", when ask-all
  answers all-answers: first yes-all "Download", second no-all "Not now", when ask-all
  row remove: words "Remove all NOAA charts", below "Frees 96 MB", press remove-all "Remove", unless ask-remove ask-remove-more removed agree loading paused full
  row remove-more: words "Remove all NOAA charts", below "Frees 0.6 GB", press remove-loaded "Remove", when loading paused full
  row ask-remove: words "Remove all 118 charts?", below "This frees 96 MB, and stops new charts and updates. Your own charts stay.", when ask-remove
  row ask-remove-more: words "Remove all 2,310 charts?", below "This frees 0.6 GB, and stops the download and all updates. Your own charts stay.", when ask-remove-more
  answers remove-answers: first yes-remove "Remove", second no-remove "Keep them", when ask-remove ask-remove-more
  note by-themselves: words "Charts come by themselves where you look.", unless stopped stopped-old removed agree

  label own-name: words "Your own charts"
  card own
  row folder: words "Chesapeake", below "1 chart, 2 MB", end next
  pair add: first file "Add a file", second folder-add "Add a folder"

  label online-name: words "Online, from others"
  card online
  row source: words "Satellite picture", below "Not for navigation. Lookout does not check this chart.", end next, when online
  row add-online: words "Add an online chart", end next

moment open        "On most days"
moment pointer     "The pointer is on a row"                 new pointer
moment keys        "The arrow keys are on a row"             new focus
moment view        "Charts come for what you look at"
moment ask-all     "After a press on Download"
moment loading     "While everything downloads"
moment paused      "A network that costs money"
moment full        "The device is full"
moment stopped     "After a press on Stop"
moment ask-remove  "After a press on Remove"
moment ask-remove-more  "Remove, while everything downloads"
moment removed     "After the removal"
moment stopped-old "Stopped, with charts out of date"
moment missed      "A chart that missed its update"
moment offline     "No network"
moment old         "Charts that are out of date"
moment old-offline "Charts out of date, and no network"
moment week        "No check for 9 days"
moment agree       "Before the agreement with NOAA"
moment online      "With an online chart"

show open on desktop by day
show open on tablet phone by day
show open on phone by dusk
show open on tablet by night
compare noaa: pointer keys view ask-all loading paused full stopped stopped-old ask-remove ask-remove-more removed missed offline old old-offline week agree on desktop
compare online: online on desktop
draw charts on desktop
draw charts on phone
draw shown checked everything new on desktop
draw loading ask-all all-answers add on desktop
draw checked everything loading on phone
