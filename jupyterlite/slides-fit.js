/* Shrink-to-fit for the nbconvert reveal.js deck.
 *
 * The deck is laid out on a fixed 960x700 logical canvas. Raising the code
 * font to something an audience can read makes about a quarter of the slides
 * taller than that -- the longest code cells are 40 lines, which cannot fit at
 * any readable size. Rather than drop the font back to 19px everywhere, or
 * silently cut the bottom off, scale down only the slides that need it.
 *
 * reveal.js is loaded as an ES module here, so there is no global `Reveal` to
 * hook 'slidechanged' on; a cheap poll on the .present element is enough. */
(function () {
  var CANVAS_H = 700;
  var MIN_ZOOM = 0.5;

  function current() {
    return document.querySelector('.reveal section.present section.present') ||
           document.querySelector('.reveal section.present');
  }

  function fit(el) {
    if (!el) return;
    el.style.zoom = '';                  // measure at natural size
    var natural = el.scrollHeight;
    if (natural <= CANVAS_H + 4) return;
    el.style.zoom = Math.max(MIN_ZOOM, CANVAS_H / natural);
  }

  var last = null;
  function tick() {
    var el = current();
    if (el && el !== last) { last = el; fit(el); }
  }

  window.addEventListener('load', function () { last = null; tick(); });
  window.addEventListener('resize', function () { last = null; });
  setInterval(tick, 150);
})();
