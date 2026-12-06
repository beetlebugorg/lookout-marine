// The header of this site: its place in the kit menu, its glyph and name,
// its links (at most five; bb-keep stays on a phone), and the close sites.
// "active" is a pattern of the path that marks a link as the current one.
export default {
  // The line of this site in beetlebug.org/kit/menu.html.
  menu: {url: 'https://beetlebug.org/lookout-marine/', glyph: 'lm', name: 'lookout marine', note: 'ENC chartplotter'},
  glyph: 'lm',
  name: 'lookout marine',
  links: [
    {to: '/user-guide/getting-started', label: 'User guide', keep: true, active: '/user-guide/'},
    {to: '/developer-guide/architecture', label: 'Developer guide', active: '/developer-guide/'},
    {to: '/roadmap', label: 'Roadmap', active: '^/lookout-marine/roadmap'},
    {href: 'https://github.com/beetlebugorg/lookout-marine', label: 'GitHub'},
  ],
  sibs: [
    {href: 'https://beetlebug.org/tile57/', label: 'tile57'},
    {href: 'https://beetlebug.org/chartplotter/', label: 'chartplotter'},
  ],
};
