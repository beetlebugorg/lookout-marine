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

  // The beetlebug site kit (static/kit/, from beetlebug.org/kit/ by its
  // sync.sh): the header rules and the theme button. The header itself is
  // src/theme/Navbar/.
  stylesheets: [{href: '/lookout-marine/kit/bb.css'}],
  scripts: [{src: '/lookout-marine/kit/bb.js', defer: true}],

  // The full beacon, sector lights off. It carries its own DEPDW ground, so it
  // stays legible on a light or a dark tab bar. Docusaurus prefixes baseUrl here.
  favicon: 'lookout-beacon.svg',

  headTags: [
    // bb-head.html of the kit: the theme choice before the first paint.
    {tagName: 'script', attributes: {}, innerHTML: 'try{var t=localStorage.getItem("beetlebug-theme");if(t=="light"||t=="dark")document.documentElement.dataset.theme=t}catch(e){}'},
    // menu.js of the kit puts the project menu of beetlebug.org/kit/menu.html in the header.
    {tagName: 'script', attributes: {src: 'https://beetlebug.org/kit/menu.js', defer: true}},
    // Docusaurus reads its own key "theme" before the first paint. It
    // takes the choice of the kit, which may come from another site.
    {
      tagName: 'script',
      attributes: {},
      innerHTML:
        'try{var t=localStorage.getItem("beetlebug-theme");if(t=="light"||t=="dark")localStorage.setItem("theme",t);else localStorage.removeItem("theme")}catch(e){}',
    },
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

  clientModules: ['./src/clientModules/bb-theme.js'],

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
          // custom.css @imports the token files itself. bb-site.css and
          // beetlebug.css load after it and hold the site kit look.
          customCss: ['./src/css/custom.css', './src/css/bb-site.css', './src/css/beetlebug.css'],
        },
      }),
    ],
  ],

  themeConfig:
    /** @type {import('@docusaurus/preset-classic').ThemeConfig} */
    ({
      // Auto follows the system. The kit theme button sets the choice.
      colorMode: {respectPrefersColorScheme: true},
      navbar: {
        // The header is the kit header of src/theme/Navbar/. These items
        // are the main menu of the mobile sidebar.
        title: 'lookout marine',
        items: [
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
