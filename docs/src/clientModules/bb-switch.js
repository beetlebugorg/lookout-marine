// Closes the beetlebug project switcher on an outside click and on Escape.
if (typeof document !== 'undefined') {
  const open = () => document.querySelector('details.bb-switch[open]');
  document.addEventListener('click', (e) => {
    const d = open();
    if (d && !d.contains(e.target)) d.removeAttribute('open');
  });
  document.addEventListener('keydown', (e) => {
    const d = open();
    if (e.key === 'Escape' && d) {
      d.removeAttribute('open');
      d.querySelector('summary').focus();
    }
  });
}
