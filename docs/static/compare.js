const choices = [...document.querySelectorAll("[data-choice]")];
const sizes = document.querySelectorAll("[data-size]");
const frame = document.querySelector("iframe");
const popout = document.querySelector("#open-design");

function showChoice(reload = false) {
  const current = choices.find(a => a.dataset.choice === location.hash.slice(1)) || choices[0];
  for (const link of choices) {
    if (link === current) link.setAttribute("aria-current", "true");
    else link.removeAttribute("aria-current");
  }
  popout.href = current.href;
  if (reload || frame.src !== current.href) frame.src = current.href;
}

for (const link of choices) {
  link.addEventListener("click", event => {
    if (event.metaKey || event.ctrlKey || event.shiftKey) return;
    event.preventDefault();
    history.replaceState(null, "", "#" + link.dataset.choice);
    showChoice(true);
  });
}
for (const button of sizes) {
  button.addEventListener("click", () => {
    document.querySelector("main").classList.toggle("phone", button.dataset.size === "phone");
    for (const size of sizes) size.setAttribute("aria-pressed", String(size === button));
  });
}
window.addEventListener("hashchange", () => showChoice(true));
showChoice();
