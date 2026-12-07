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
function play(el, delay = 0) {
  const keyframes = effects[el.dataset.motion] ?? effects["fade-up"];
  const speed = el.dataset.motionSpeed ?? "slow";
  el.animate(keyframes, {
    duration: motion.duration[speed],
    easing: motion.ease.out,
    delay,
    fill: "backwards",
  });
}

// Children of [data-motion-group] come in one after another.
function playGroup(group) {
  [...group.querySelectorAll("[data-motion]")].forEach((el, i) =>
    play(el, Math.min(i, MAX_STAGGERED - 1) * motion.stagger)
  );
}

// Once, when 20% is in view; never again when scrolling back.
if (!reduced) {
  const observer = new IntersectionObserver((entries) => {
    for (const { target, isIntersecting } of entries) {
      if (!isIntersecting) continue;
      target.hasAttribute("data-motion-group") ? playGroup(target) : play(target);
      observer.unobserve(target);
    }
  }, { threshold: 0.2 });

  document
    .querySelectorAll("[data-motion-group], [data-motion]:not([data-motion-group] [data-motion])")
    .forEach((el) => observer.observe(el));
}
