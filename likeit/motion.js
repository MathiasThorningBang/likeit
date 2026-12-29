// motion.js: entrances for this project's pages, as MOTION.md describes them.
// Mark elements with data-motion and the effect plays once when they scroll into view.
// The values are MOTION.md's tokens; keep them the same as tokens.css (--ease-*, --duration-*).
// A page uses it with <script src="../motion.js" defer></script>.

const motion = {
  duration: { fast: 150, base: 200, slow: 480 },
  ease: {
    out: "cubic-bezier(0.23, 1, 0.32, 1)",
    inOut: "cubic-bezier(0.77, 0, 0.175, 1)",
  },
  stagger: 60,
};

// At most six siblings stagger; the rest come in with the sixth.
const MAX_STAGGERED = 6;

const effects = {
  "fade-up": [
    { opacity: 0, transform: "translateY(16px)" },
    { opacity: 1, transform: "none" },
  ],
  "fade-in": [{ opacity: 0 }, { opacity: 1 }],
  "scale-in": [
    { opacity: 0, transform: "scale(0.95)" },
    { opacity: 1, transform: "none" },
  ],
};

// Reduced motion skips entrances: the page shows the final state. So does a page in a
// frame (a likeit board), where a hidden frame's entrance can stall at opacity 0.
const reduced = matchMedia("(prefers-reduced-motion: reduce)").matches || window.top !== window;

// Entrances take the slow duration unless data-motion-speed says otherwise. The hidden
// state comes from the animation (fill: backwards), so a page without JS shows everything.
// It's made paused when the page loads, so an element never shows and then hides to fade in.
function prepare(el, delay = 0) {
  const keyframes = effects[el.dataset.motion] ?? effects["fade-up"];
  const speed = el.dataset.motionSpeed ?? "slow";
  const animation = el.animate(keyframes, {
    duration: motion.duration[speed],
    easing: motion.ease.out,
    delay,
    fill: "backwards",
  });
  animation.pause();
  return animation;
}

// Children of [data-motion-group] come in one after another.
function prepareGroup(group) {
  return [...group.querySelectorAll("[data-motion]")].map((el, i) =>
    prepare(el, Math.min(i, MAX_STAGGERED - 1) * motion.stagger)
  );
}

// Once, when 20% is in view; never again when scrolling back.
if (!reduced) {
  const waiting = new Map();
  const observer = new IntersectionObserver((entries) => {
    for (const { target, isIntersecting } of entries) {
      if (!isIntersecting) continue;
      // Not one that's finished already: likeit does that before it pictures a page.
      waiting.get(target).filter((a) => a.playState === "paused").forEach((a) => a.play());
      observer.unobserve(target);
    }
  }, { threshold: 0.2 });

  document
    .querySelectorAll("[data-motion-group], [data-motion]:not([data-motion-group] [data-motion])")
    .forEach((el) => {
      // 20% of an element this tall never fits in the window: it stays visible.
      if (el.offsetHeight * 0.2 >= innerHeight) return;
      waiting.set(el, el.hasAttribute("data-motion-group") ? prepareGroup(el) : [prepare(el)]);
      observer.observe(el);
    });
}
