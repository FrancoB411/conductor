// The adapter icon animation of the landing page (conductor#46): the AI coding tool icon turns between the tools, and
// the model icon's nodes hover. From the vault design designs/conductor-landing/ (commit bddff87). Each part runs only
// when its icon is on the page, as the landing page has the tool icon and no model icon. It stops under reduced
// motion. An ES module: app.js bundles it, and the design test/visual/designs/landing.html loads the same file.
const modelGlyph = document.querySelector('.model-glyph');
const nodes = modelGlyph ? [...modelGlyph.querySelectorAll('circle')] : [];
const links = modelGlyph?.querySelector('path');
const origins = nodes.map(node => [Number(node.getAttribute('cx')), Number(node.getAttribute('cy'))]);
const initialLinks = links?.getAttribute('d');
const reduceMotion = matchMedia('(prefers-reduced-motion: reduce)');
const toolCarousel = document.querySelector('.tool-carousel');
const tools = ['claude','gemini','hermes'];
let clock = 0;
let lastFrame = null;
let request = 0;
let onScreen = false;

function hoverNodes(time) {
  if (lastFrame !== null) clock += Math.min(50,time-lastFrame);
  lastFrame = time;
  const turn = Math.floor(clock/2000);
  const phase = Math.min(1,Math.max(0,(clock%2000-1500)/500));
  const angle = phase*180;
  const swapped = phase >= .5;
  const activeTool = tools[(turn+(swapped ? 1 : 0))%tools.length];
  if (toolCarousel) {
    toolCarousel.dataset.tool = activeTool;
    toolCarousel.querySelector('.tool-'+activeTool).style.transform = `rotateY(${angle-(swapped ? 180 : 0)}deg)`;
  }

  const t = time / 1000;
  const points = origins.map(([x,y],i) => [
    (x + .76*Math.sin(t*1.13+i*1.71) + .28*Math.sin(t*1.81+i*.74)).toFixed(2),
    (y + .88*Math.sin(t*.93+i*2.27) + .26*Math.cos(t*1.56+i*1.13)).toFixed(2),
  ]);
  nodes.forEach((node,i) => {
    node.setAttribute('cx',points[i][0]);
    node.setAttribute('cy',points[i][1]);
  });
  const point = i => points[i].join(' ');
  if (links) links.setAttribute('d', [0,1].flatMap(left => [2,3,4].map(middle =>
    `M${point(left)}L${point(middle)}L${point(left+5)}`)).join(''));
  request = requestAnimationFrame(hoverNodes);
}

function syncMotion() {
  cancelAnimationFrame(request);
  lastFrame = null;
  if (reduceMotion.matches) {
    if (toolCarousel) {
      toolCarousel.dataset.tool = 'claude';
      toolCarousel.querySelector('.tool-claude').style.transform = 'none';
    }
    nodes.forEach((node,i) => {
      node.setAttribute('cx',origins[i][0]);
      node.setAttribute('cy',origins[i][1]);
    });
    if (links) links.setAttribute('d',initialLinks);
  } else if (onScreen && !document.hidden) {
    request = requestAnimationFrame(hoverNodes);
  }
}

const watched = modelGlyph || toolCarousel;
if (watched) new IntersectionObserver(([entry]) => {
  onScreen = entry.isIntersecting;
  syncMotion();
}).observe(watched);
reduceMotion.addEventListener('change',syncMotion);
document.addEventListener('visibilitychange',syncMotion);
