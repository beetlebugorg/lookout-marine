# Lookout Marine docs

The documentation site. [Flight Manual](https://beetlebug.org/flight-manual/) builds it from `site.fm` at the top of the repository. The pages are in `docs/`, and the screenshots are in `docs/img/`.

From the top of the repository:

```sh
flight-manual serve              # a local server that builds again on each change
flight-manual build -strict _site
```

A test looks up what the pages say in the source: the listings compile, and each file, build step, and name is there. Run it before you commit a page:

```sh
ZTK_HEADLESS=1 ztk --allow exec docs/test/pages.tcl
```

The comments that a page can give it stand at the top of `docs/test/pages.tcl`.

The order of the menu is in `site.fm`. The style is in `fm/style/`: `lookout.css` has the tokens of the design and the styles of the landing, the annotated screenshots, and the tabs. The plugin `fm/docusaurus.tcl` reads the front matter, the admonitions, the explicit heading ids, and the tabs of the pages.

## The guide as a book

Flight Manual can also set the pages as one PDF book, and a PDF of each page. `fm/style/pdf.style` has its look: IBM Plex Serif for the text, Inter for the headings, the navy of the app on the section numbers, and a page that is good in black and white. Each build of the site makes it, as `lookout-marine.pdf`. This key of `site.fm` turns it on:

```
pdf {
    subtitle  {The guide}
    publisher beetlebug
    size      7.5x9.7
    skip      {docs/docs/intro.md docs/docs/developer-guide/android.md}
    cover     docs/fm/book/cover.jpg
}
```

`skip` keeps the start page out of the book: it is a landing page of raw HTML, and a book cannot set it. The page about Android stays on the site and out of the book, as it is about the app before the new one.

`cover` is the first page of the book. Jeremy chose it: a real chart of Annapolis and the Severn River, as Lookout draws it by day, inside the ring of a compass, with the boat of the app, on a page of light paper. The chart is of NOAA and in the public domain. `fm/book/cover.svg` is the drawing with the picture of the chart inside, and `cover.jpg` is the same at 300 pixels for each inch (2250 by 2910), which the book takes. `cover-dark.svg` and `cover-dark.jpg` are the same cover with the chart at night on a dark page: to take it, name it in `cover`. After a change of a drawing, make the JPEG again in a browser that has Inter, at 750 by 970 points and three pixels for each point.

The book cannot read WebP. So each picture of a page needs a JPEG beside it with the same name, `NAME.jpg` beside `NAME.webp`, and the build fails without it.

## The pictures of the guide

They lie outside of git, as one set in the pre-release `pictures` of this repository, and `docs/pictures.tsv` names the set that the guide uses with the sha256 of each picture. Before a build of the site, at home too, put them into `docs/docs/img`:

```sh
sh docs/pictures.sh fetch
```

A file whose sha256 is not the one of the list stops the fetch, and the folder stays as it was.

The job "Pictures" (`.github/workflows/pictures.yml`) makes a new set with the real app and no window (`ztk/design/guide.sh`). At each change of `ztk/` on main it makes a set and keeps it at the run for seven days: a red run says that the app makes its pictures no more. Only a start by hand adds the set to the release. Each PNG becomes `NAME.webp` for the site and `NAME.jpg` for the book, each at most 200 KB. The job never replaces a file of the release. Its summary shows the new list: look at the pictures, then commit the list. The charts of the pictures are a fixed set of the charts of Maryland of NOAA in the same release, also named in the list; for new charts, start the job by hand with `charts` set to `noaa`.

The owner makes the release once, as a pre-release with the tag `pictures` and this text: "The pictures of the guide of Lookout for the build of the website, and the NOAA charts they were made with, which are never for navigation. Nobody needs to download them."

CI builds this site and deploys it to GitHub Pages. See `.github/workflows/docs.yml`.
