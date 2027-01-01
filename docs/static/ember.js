const hero = document.querySelector(".hero");
const ember = hero.querySelector(".ember");
const toy = ember.querySelector(".ember-toy");
const image = toy.querySelector("img");
const eyes = toy.querySelector(".ember-gaze");
const [left, right] = toy.querySelectorAll(".ember-glow");
const play = ember.querySelector(".ember-play");
const reduced = matchMedia("(prefers-reduced-motion: reduce)");

let inView = false;
let animated = false;
let pointer, frame, blinkTimer, playTimer;

function look() {
  frame = null;
  // Measure the stationary figure so the toy's own tilt cannot move the target.
  const rect = ember.getBoundingClientRect();
  const x = (pointer.clientX - rect.left) / rect.width;
  const y = (pointer.clientY - rect.top) / rect.height;

  // Aim from the midpoint between the eyes. Depth softens the turn near the center.
  const dx = x - .506;
  const dy = y - .374;
  const distance = Math.hypot(dx, dy, .18);
  const tilt = Math.max(-1, Math.min(1, dx * 1.6)) * 4;

  // The gaze moves in the SVG's 1254-unit coordinate system.
  eyes.style.transform = `translate(${18 * dx / distance}px, ${13 * dy / distance}px)`;
  toy.style.transform = `translateY(${dy / distance}%) rotate(${tilt}deg)`;

  const charge = tip => Math.max(0, Math.min(1, (.29 - Math.hypot(x - tip, y - .15)) * 6));
  left.style.setProperty("--charge", charge(.12));
  right.style.setProperty("--charge", charge(.88));
}

function rest() {
  cancelAnimationFrame(frame);
  pointer = null;
  frame = null;
  eyes.style.transform = "";
  toy.style.transform = "";
  left.style.removeProperty("--charge");
  right.style.removeProperty("--charge");
}

function scheduleBlink() {
  clearTimeout(blinkTimer);
  if (animated) blinkTimer = setTimeout(blink, 2600 + Math.random() * 3400);
}

function blink() {
  ember.classList.add("is-blinking");
  scheduleBlink();
}

ember.addEventListener("animationend", event => {
  if (event.animationName === "ember-blink") ember.classList.remove("is-blinking");
});

hero.addEventListener("pointermove", event => {
  if (!animated || event.pointerType === "touch") return;
  pointer = event;
  if (!frame) frame = requestAnimationFrame(look);
});
hero.addEventListener("pointerleave", rest);
hero.addEventListener("pointercancel", rest);
window.addEventListener("blur", rest);

play.addEventListener("click", () => {
  if (ember.classList.contains("is-playing")) return;
  if (animated) blink();
  ember.classList.add("is-playing");
  playTimer = setTimeout(() => ember.classList.remove("is-playing"), 550);
});

function syncMotion() {
  const visible = inView && !document.hidden;
  animated = visible && !reduced.matches;
  clearTimeout(playTimer);
  ember.classList.remove("is-blinking", "is-playing");
  ember.classList.toggle("is-active", visible);
  rest();
  scheduleBlink();
}

function activate() {
  play.hidden = false;
  new IntersectionObserver(([entry]) => {
    inView = entry.isIntersecting;
    syncMotion();
  }).observe(ember);
  document.addEventListener("visibilitychange", syncMotion);
  reduced.addEventListener("change", syncMotion);
}

if (image.complete && image.naturalWidth) activate();
else image.addEventListener("load", activate, { once: true });
