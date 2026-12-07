# Lookout Marine docs

The documentation site. [Flight Manual](https://beetlebug.org/flight-manual/) builds it from `site.fm` at the top of the repository. The pages are in `docs/`, and the screenshots are in `docs/img/`.

From the top of the repository:

```sh
flight-manual serve              # a local server that builds again on each change
flight-manual build -strict _site
```

The order of the menu is in `site.fm`. The style is in `fm/style/`: `lookout.css` has the tokens of the design and the styles of the landing, the annotated screenshots, and the tabs. The plugin `fm/docusaurus.tcl` reads the front matter, the admonitions, the explicit heading ids, and the tabs of the pages.

CI builds this site and deploys it to GitHub Pages. See `.github/workflows/docs.yml`.
