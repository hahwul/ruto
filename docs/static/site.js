const base = document.body.dataset.base;
const root = document.documentElement.dataset;
const find = selector => document.querySelector(selector);
const all = selector => [...document.querySelectorAll(selector)];
if (!navigator.platform.includes("Mac")) find(".search-button kbd").textContent = "Ctrl K";

if (window !== window.top) {
  for (const link of all('a[href^="https://github.com/"]')) {
    link.target = "_blank";
    link.rel = "noopener";
  }
}
find("[data-theme-toggle]").addEventListener("click", () => {
  root.theme = root.theme === "light" ? "dark" : "light";
  try { localStorage.setItem(root.themeKey, root.theme); } catch {}
});

const menu = find("[data-menu]");
const nav = document.getElementById(menu.getAttribute("aria-controls"));
function toggleMenu(open) {
  menu.setAttribute("aria-expanded", String(open));
  nav.classList.toggle("open", open);
}
menu.addEventListener("click", () => toggleMenu(!nav.classList.contains("open")));
document.addEventListener("click", event => {
  if (!menu.contains(event.target)) toggleMenu(false);
});
document.addEventListener("keydown", event => {
  if (event.key === "Escape" && nav.classList.contains("open")) {
    toggleMenu(false);
    menu.focus();
  }
});

// Hwaro supplies the section links, including when scripts are disabled.
const sections = all(".contents a").map(link => ({
  link,
  heading: document.getElementById(decodeURIComponent(link.hash.slice(1))),
})).filter(section => section.heading);
if (sections.length) {
  let active;
  function markSection() {
    const atBottom = scrollY > 0 && Math.ceil(scrollY + innerHeight) >= document.documentElement.scrollHeight;
    // Several anchors can share the last viewport on a short page.
    const current = atBottom
      ? sections.find(({ link, heading }) => link.hash === location.hash && heading.getBoundingClientRect().top >= 0) || sections.at(-1)
      : sections.findLast(({ heading }) => heading.getBoundingClientRect().top <= 100) || sections[0];
    if (current === active) return;
    active?.link.removeAttribute("aria-current");
    current.link.setAttribute("aria-current", "location");
    active = current;
  }
  markSection();
  window.addEventListener("scroll", markSection, { passive: true });
  window.addEventListener("resize", markSection);
  window.addEventListener("hashchange", markSection);
}

let timer;
function notify(message) {
  clearTimeout(timer);
  find(".notice").textContent = message;
  timer = setTimeout(() => { find(".notice").textContent = ""; }, 2300);
}
const codeLabels = {
  sh: "Shell", bash: "Shell", shell: "Shell", powershell: "PowerShell",
  yaml: "YAML", crystal: "Crystal", rutofile: "Rutofile", ruto: "Rutofile", output: "Output",
};
for (const block of all(".reader pre")) {
  const box = document.createElement("div");
  box.className = "snippet";
  const bar = find("#copy-template").content.cloneNode(true);
  const format = [...(block.querySelector("code")?.classList || [])]
    .find(name => name.startsWith("language-"))?.slice(9);
  bar.querySelector("span").textContent = codeLabels[format] || format || "Code";
  block.before(box);
  box.append(bar, block);
}
// Make horizontally scrollable examples reachable with a keyboard.
const overflow = new ResizeObserver(entries => {
  for (const {target} of entries) {
    if (target.scrollWidth > target.clientWidth) target.tabIndex = 0;
    else target.removeAttribute("tabindex");
  }
});
for (const block of all("pre")) overflow.observe(block);
for (const button of all("[data-copy]")) {
  button.addEventListener("click", async () => {
    const content = button.closest(".snippet, .code-panel").querySelector("pre:not([hidden]) code").textContent;
    try {
      await navigator.clipboard.writeText(content.trimEnd());
      notify("Copied to clipboard");
    } catch {
      notify("Copy unavailable. Select the text to copy it.");
    }
  });
}
for (const panel of all("[data-tabs]")) {
  const tabs = panel.querySelectorAll("button[aria-controls]");
  for (const tab of tabs) {
    tab.addEventListener("click", () => {
      for (const other of tabs) {
        other.setAttribute("aria-pressed", String(tab === other));
        document.getElementById(other.getAttribute("aria-controls")).hidden = tab !== other;
      }
    });
  }
}

async function getJSON(path) {
  const response = await fetch(base + path);
  if (!response.ok) throw new Error(response.statusText);
  return response.json();
}

// All eight previews are captured from the CLI against the displayed Rutofile.
async function buildDemo() {
  const tools = all(".tools input");
  const route = find(".route strong");
  const reason = find(".route p");
  const result = find("#rutofile");
  const output = find("#plan code");
  const plans = await getJSON("/build-plans.json").catch(() => null);
  if (!plans) {
    route.textContent = "Preview unavailable";
    reason.textContent = "Reload the page or try the example in your terminal.";
    output.textContent = "ruto --dry-run build";
    for (const input of tools) input.disabled = true;
    return;
  }
  function update() {
    const names = tools.filter(input => input.checked).map(input => input.name);
    const plan = plans[names.join(",")];
    result.dataset.result = plan.route;
    output.textContent = plan.output;
    if (plan.route === "local") {
      route.textContent = "Local build";
      reason.textContent = "Crystal and Shards are available. Ruto picks the first complete route.";
    } else if (plan.route === "docker") {
      route.textContent = "Docker build";
      reason.textContent = names.includes("crystal")
        ? "The deps task needs Shards. Ruto skips that route and chooses Docker."
        : "Crystal is missing. Ruto chooses the Docker command.";
    } else {
      route.textContent = "No available route";
      reason.textContent = "Enable both Crystal and Shards, or enable Docker. No commands run.";
    }
  }
  for (const input of tools) input.addEventListener("change", update);
  update();
}
if (find(".demo")) buildDemo();

// Defer loading Hwaro's search index until the first request.
const dialog = find("#search");
const input = dialog.querySelector("input");
const results = dialog.querySelector(".results");
let pages;
function renderResults() {
  if (!pages) return;
  const query = input.value.trim().toLowerCase();
  results.replaceChildren();
  for (const item of pages) {
    const titleMatch = item.title.toLowerCase().includes(query);
    const at = item.content.toLowerCase().indexOf(query);
    if (!titleMatch && at < 0) continue;
    const link = document.createElement("a");
    // Hwaro's index already includes the path portion of base_url.
    link.href = item.url;
    link.textContent = item.title;
    const snippet = document.createElement("small");
    const start = Math.max(0, at - 30);
    snippet.textContent = (start ? "…" : "") + item.content.slice(start, start + 96).trim() + "…";
    link.append(snippet);
    results.append(link);
  }
  if (!results.children.length) {
    const empty = document.createElement("p");
    empty.textContent = "No matches. Try “build” or “--tools”.";
    results.append(empty);
  }
}
async function search() {
  toggleMenu(false);
  dialog.showModal();
  input.focus();
  input.select();
  if (!pages) {
    results.textContent = "Loading documentation…";
    try {
      pages = (await getJSON("/search.json")).filter(page => page.content);
    } catch {
      results.textContent = "Search unavailable. Close and reopen to try again.";
      return;
    }
  }
  renderResults();
}
find("[data-search]").addEventListener("click", search);
input.addEventListener("input", renderResults);
dialog.addEventListener("click", event => {
  if (event.target === dialog) dialog.close();
});
input.addEventListener("keydown", event => {
  if (event.key === "Enter" || event.key === "ArrowDown") {
    event.preventDefault();
    const match = results.querySelector("a");
    if (event.key === "Enter") match?.click();
    else match?.focus();
  }
});
document.addEventListener("keydown", event => {
  if ((event.metaKey || event.ctrlKey) && event.key.toLowerCase() === "k") {
    event.preventDefault();
    if (dialog.open) dialog.close();
    else search();
  }
});
