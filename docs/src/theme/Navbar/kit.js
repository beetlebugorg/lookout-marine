// The project switcher of the beetlebug site kit: the inside of
// details.bb-switch in bb-header.html, with no change. To update it, copy
// the new bb-header.html of beetlebug.org/kit/ in here. The full project
// menu comes from beetlebug.org/kit/menu.html at run time: the head loads
// menu.js. This short menu (the home link and the line of this site) is
// for a page with no script.
const SWITCH = "    <summary aria-label=\"beetlebug projects\"><svg width=\"18\" height=\"18\" viewBox=\"0 0 32 32\" fill=\"none\" stroke=\"currentColor\" stroke-width=\"2\" stroke-linecap=\"round\" aria-hidden=\"true\"><path d=\"M11 6.5 8.5 3.5M21 6.5l2.5-3\"/><circle cx=\"16\" cy=\"9\" r=\"4\"/><path d=\"M16 13c-5.5 0-8.5 4-8.5 8.5S11 29 16 29s8.5-3 8.5-7.5S21.5 13 16 13Z\"/><path d=\"M16 13v16\"/><path d=\"M7.5 18 4 16.5M7.6 23.5 4 25M24.5 18l3.5-1.5M24.4 23.5 28 25\"/></svg><span>beetlebug</span><span class=\"bb-caret\">\u25be</span></summary>\n    <div class=\"bb-menu\" role=\"menu\">\n      <a class=\"bb-home\" href=\"https://beetlebug.org/\"><span class=\"bb-glyph\"><svg width=\"16\" height=\"16\" viewBox=\"0 0 32 32\" fill=\"none\" stroke=\"currentColor\" stroke-width=\"2\" stroke-linecap=\"round\" aria-hidden=\"true\"><path d=\"M11 6.5 8.5 3.5M21 6.5l2.5-3\"/><circle cx=\"16\" cy=\"9\" r=\"4\"/><path d=\"M16 13c-5.5 0-8.5 4-8.5 8.5S11 29 16 29s8.5-3 8.5-7.5S21.5 13 16 13Z\"/><path d=\"M16 13v16\"/><path d=\"M7.5 18 4 16.5M7.6 23.5 4 25M24.5 18l3.5-1.5M24.4 23.5 28 25\"/></svg></span><span class=\"bb-name\">beetlebug.org</span><small>All projects and builds</small></a>\n      {{SELF}}\n    </div>";

// The switcher with the line of this site in menu.html, with aria-current.
const esc = (s) => s.replace(/&/g, '&amp;').replace(/</g, '&lt;').replace(/"/g, '&quot;');
export function kitSwitch(menu) {
  const self = `<a href="${esc(menu.url)}" aria-current="page"><span class="bb-glyph">${esc(menu.glyph)}</span>` +
    `<span class="bb-name">${esc(menu.name)}</span><small>${esc(menu.note)}</small></a>`;
  return SWITCH.replace('{{SELF}}', self);
}
