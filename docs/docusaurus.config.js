// @ts-check
import {themes as prismThemes} from 'prism-react-renderer';

/** @type {import('@docusaurus/types').Config} */
const config = {
  title: 'Lookout Marine',
  tagline: '⚓ A fast, native chartplotter over one shared S-101 chart core.',

  url: 'https://beetlebugorg.github.io',
  baseUrl: '/lookout-marine/',

  organizationName: 'beetlebugorg',
  projectName: 'lookout-marine',

  // The full beacon, sector lights off. It carries its own DEPDW ground, so it
  // stays legible on a light or a dark tab bar. Docusaurus prefixes baseUrl here.
  favicon: 'lookout-beacon.svg',

  headTags: [
    // type= is what makes a browser prefer the SVG over a cached .ico.
    {
      tagName: 'link',
      attributes: {
        rel: 'icon',
        type: 'image/svg+xml',
        href: '/lookout-marine/lookout-beacon.svg',
      },
    },
    // Safari's pinned tab wants a single-colour mask; that is what the mono
    // mark is for. It paints in the tab's accent, so hand it the docs primary.
    {
      tagName: 'link',
      attributes: {
        rel: 'mask-icon',
        href: '/lookout-marine/lookout-beacon-mono.svg',
        color: '#0b6ea8',
      },
    },
    // NO apple-touch-icon yet: the pack's 256 raster still has the sector
    // lights baked in. Add it back when the regenerated ladder lands.
  ],

  clientModules: ['./src/clientModules/bb-switch.js'],

  onBrokenLinks: 'warn',

  markdown: {
    hooks: {
      onBrokenMarkdownLinks: 'warn',
    },
  },

  i18n: {
    defaultLocale: 'en',
    locales: ['en'],
  },

  presets: [
    [
      'classic',
      /** @type {import('@docusaurus/preset-classic').Options} */
      ({
        docs: {
          routeBasePath: '/',
          sidebarPath: './sidebars.js',
          editUrl: 'https://github.com/beetlebugorg/lookout-marine/tree/main/docs/',
        },
        blog: false,
        theme: {
          // custom.css @imports the token files itself. beetlebug.css loads
          // after it and holds the site kit look.
          customCss: ['./src/css/custom.css', './src/css/beetlebug.css'],
        },
      }),
    ],
  ],

  themeConfig:
    /** @type {import('@docusaurus/preset-classic').ThemeConfig} */
    ({
      navbar: {
        // The logo is the kit glyph (beetlebug.css) and the name.
        title: 'lookout marine',
        items: [
          // The beetlebug project switcher, from the site kit. CSS puts it before the logo.
          {
            type: 'html',
            position: 'left',
            className: 'bb-item',
            value: '<details class="bb-switch"><summary aria-label="beetlebug projects"><svg width="18" height="18" viewBox="0 0 32 32" fill="none" stroke="currentColor" stroke-width="2" stroke-linecap="round" aria-hidden="true"><path d="M11 6.5 8.5 3.5M21 6.5l2.5-3"/><circle cx="16" cy="9" r="4"/><path d="M16 13c-5.5 0-8.5 4-8.5 8.5S11 29 16 29s8.5-3 8.5-7.5S21.5 13 16 13Z"/><path d="M16 13v16"/><path d="M7.5 18 4 16.5M7.6 23.5 4 25M24.5 18l3.5-1.5M24.4 23.5 28 25"/></svg><span>beetlebug</span><span class="bb-caret">▾</span></summary><div class="bb-menu"><a class="bb-home" href="https://beetlebug.org/"><span class="bb-glyph"><svg width="16" height="16" viewBox="0 0 32 32" fill="none" stroke="currentColor" stroke-width="2" stroke-linecap="round" aria-hidden="true"><path d="M11 6.5 8.5 3.5M21 6.5l2.5-3"/><circle cx="16" cy="9" r="4"/><path d="M16 13c-5.5 0-8.5 4-8.5 8.5S11 29 16 29s8.5-3 8.5-7.5S21.5 13 16 13Z"/><path d="M16 13v16"/><path d="M7.5 18 4 16.5M7.6 23.5 4 25M24.5 18l3.5-1.5M24.4 23.5 28 25"/></svg></span><span class="bb-name">beetlebug.org</span><small>All projects and builds</small></a><p>Toolkit</p><a href="https://beetlebug.org/ztcl/"><span class="bb-glyph">tcl</span><span class="bb-name">ztcl</span><small>Tcl in Zig</small></a><a href="https://beetlebug.org/ztk/"><span class="bb-glyph">tk</span><span class="bb-name">ztk</span><small>Tk in Zig</small></a><p>Desktop</p><a href="https://beetlebug.org/boxedin/"><span class="bb-glyph">bx</span><span class="bb-name">BoxedIn</span><small>Tiling for macOS</small></a><p>Printing</p><a href="https://zslice.beetlebug.org/docs.html"><span class="bb-glyph">zs</span><span class="bb-name">zslice</span><small>FDM slicer in Zig</small></a><a href="https://beetlebug.org/printdeck/"><span class="bb-glyph">pd</span><span class="bb-name">printdeck</span><small>Klipper touch deck</small></a><a href="https://printdeck.beetlebug.org/"><span class="bb-glyph">pd</span><span class="bb-name">printdeck cloud</span><small>Prints from anywhere</small></a><p>Marine</p><a href="https://beetlebug.org/lookout-marine/" aria-current="page"><span class="bb-glyph">lm</span><span class="bb-name">lookout marine</span><small>ENC chartplotter</small></a></div></details><span class="bb-sep">/</span>',
          },
          // The guide switch. activeBaseRegex lights whichever guide is being
          // read, so the capsule always states which of the two you are in.
          // (activeBasePath is the usual way to say this, but it throws during
          // static generation under bun; the regex takes the same decision.)
          {
            to: '/user-guide/getting-started',
            label: 'User guide',
            activeBaseRegex: '/user-guide/',
            position: 'left',
          },
          {
            to: '/developer-guide/architecture',
            label: 'Developer guide',
            activeBaseRegex: '/developer-guide/',
            position: 'left',
          },
          {
            href: 'https://github.com/beetlebugorg/tile57',
            label: 'Chart engine',
            position: 'right',
          },
          {
            href: 'https://github.com/beetlebugorg/lookout-marine',
            label: 'GitHub',
            position: 'right',
          },
        ],
      },
      footer: {
        // A flat list, not columns: Docusaurus renders it as one row of links,
        // which is all a five-link footer needs. No `style: dark` either — the
        // slab it paints is Infima's own navy, the one colour on the site that
        // comes from no token; without it the footer takes --chrome-panel and
        // ends the page on the same surface the rest of the chrome uses.
        //
        // Five links, each the shortest way to somewhere a visitor might
        // actually want to go. Dropped: Introduction (this is the page it
        // links to), Chart window (a page inside the user guide, reachable in
        // two clicks), Building (likewise, inside the developer guide).
        links: [
          {label: 'Getting started', to: '/user-guide/getting-started'},
          {label: 'Developer guide', to: '/developer-guide/architecture'},
          {label: 'Roadmap', to: '/roadmap'},
          {
            label: 'GitHub',
            href: 'https://github.com/beetlebugorg/lookout-marine',
          },
          {
            label: 'Chart engine',
            href: 'https://github.com/beetlebugorg/tile57',
          },
        ],
        copyright: `Copyright © ${new Date().getFullYear()} Jeremy Collins.`,
      },
      prism: {
        theme: prismThemes.github,
        darkTheme: prismThemes.dracula,
        additionalLanguages: ['bash', 'json', 'c', 'zig'],
      },
    }),
};

export default config;
