---
title: Objects and marks
---

# Objects and marks

`lookout::pick` lists what is at a place. `lookout::marker` keeps the marks of the person.

All verbs of this page are questions.

## Asking what is at a place

| Verb of `lookout::pick` | What it answers |
|---|---|
| `at LON LAT` | The objects of the chart at this place, the best one first |
| `symbol X Y` | The ship or the symbol of a plugin near a point, or nothing |
| `symbol -id ID` | The same symbol again, for a card that stays open. Nothing when it is gone |
| `file CELL NAME` | `TYPE BYTES` of a text or a picture that the chart has |

On a tap, ask for a symbol first. Ask for the objects when the answer is empty.

An object is in the answer only when the chart shows it at the scale of the view. This depth contour begins at 1:21,999, so the example goes there first.

```tcl
% lookout::chart go -76.47 38.97 -scale 20000
% lookout::pick at -76.47 38.97 -command answer
ok {{title {Depth Contour} ... class DEPCNT cell US5MD1MC ... rows {{label {Depth contour} value {5.4 m} depth 0 file {}}} ...
% lookout::pick symbol 400 300 -command answer
ok {}
```

An object is a dict:

| Key | What it has |
|---|---|
| `title`, `subtitle`, `chip` | The words for the head of a card |
| `class`, `cell` | The code of the object, such as `DEPCNT`, and the name of its chart |
| `rows` | A list of dicts with `label`, `value`, `depth`, and `file`. `depth` is 1 for a row that belongs below the one before it. `file` is `text`, `picture`, or empty |
| `notes` | The texts of the chart about this object |
| `empty` | Why there is nothing to read: `attributes`, `source`, or empty |
| `source`, `raw` | The values as the chart has them, as rows and as JSON |
| `footnote` | One line with the chart and its scales |

A symbol is a dict: `id`, `lon`, `lat`, `title`, and `rows`, a list of `{KEY VALUE}`.

## Keeping marks on the chart

| Verb of `lookout::marker` | What it does | What it answers |
|---|---|---|
| `add LON LAT` | Sets a mark with the next free name | The new mark |
| `list` | | All marks |
| `at X Y` | | The mark near a point, or nothing |
| `rename ID NAME` | Gives the mark another name | Nothing |
| `remove ID` | Takes the mark away | Nothing |

A mark is a dict: `id`, `name`, `lon`, and `lat`. The marks are there again at the next start.

```tcl
% lookout::marker add -76.47 38.97 -command answer
ok {id 1 name {Mark 1} lon -76.47 lat 38.97}
% lookout::marker rename 1 "Our mooring" -command answer
ok {}
% lookout::marker at 400 300 -command answer
ok {id 1 name {Our mooring} lon -76.47 lat 38.97}
% lookout::marker remove 1 -command answer
ok {}
% lookout::marker remove 1 -command answer
error {there is no such marker}
```
