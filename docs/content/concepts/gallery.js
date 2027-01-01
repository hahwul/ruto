const sites = [...document.querySelectorAll("[data-site]")];
const logos = [...document.querySelectorAll("[data-logo]")];
const series = document.querySelector("#series");
let visible = sites;
const dialog = document.querySelector("dialog");
const frame = dialog.querySelector("iframe");
const sample = document.querySelector("#sample");
const modes = dialog.querySelectorAll("[data-view]");
let index = 0;
let collection = location.hash.endsWith("-logo") ? "#logos" : "#websites";

function preview(i, view) {
  const id = visible[(i + visible.length) % visible.length].dataset.site;
  const hash = "#" + id + (view === "desktop" ? "" : "-" + view);
  if (dialog.open) history.replaceState(null, "", hash);
  else history.pushState(null, "", hash);
  render();
}

function inspectLogo(link) {
  const surface = sample.querySelector(".identity");
  surface.dataset.logo = link.dataset.logo;
  surface.replaceChildren(link.firstElementChild.cloneNode(true));
  const [logo, symbol] = link.parentElement.querySelectorAll("[download]");
  const sizes = sample.querySelector(".sizes");
  sizes.replaceChildren();
  for (const size of [16, 32, 64]) {
    const figure = document.createElement("figure");
    const img = new Image();
    img.src = symbol.href;
    img.alt = "";
    img.width = img.height = size;
    const label = document.createElement("figcaption");
    label.textContent = size + "px";
    figure.append(img, label);
    sizes.append(figure);
  }
  sample.querySelector("p").textContent = link.parentElement.querySelector("p").textContent;
  const downloads = sample.querySelectorAll(".download");
  for (const [i, asset] of [logo, symbol].entries()) {
    downloads[i].href = asset.href;
    downloads[i].download = asset.download;
  }
}

function selectSeries(value) {
  series.value = value;
  visible = sites.filter((site, i) => {
    const hide = value !== "all" && value !== site.dataset.series;
    site.hidden = hide;
    logos[i].closest(".tile").hidden = hide;
    return !hide;
  });
  for (const count of document.querySelectorAll(".mast small")) count.textContent = visible.length;
}

series.hidden = false;
series.addEventListener("change", () => {
  selectSeries(series.value);
  window.scrollTo(0, 0);
});

function render() {
  const [id, view = "desktop"] = location.hash.slice(1).split("-");
  const current = sites.find(link => link.dataset.site === id);
  if (current?.hidden) selectSeries(current.dataset.series);
  index = visible.indexOf(current);
  if (index === -1) {
    const next = id === "logos" ? "#logos" : "#websites";
    if (next !== collection) window.scrollTo(0, 0);
    collection = next;
    document.body.dataset.collection = collection.slice(1);
    for (const link of document.querySelectorAll(".mast nav a")) {
      if (link.hash === collection) link.setAttribute("aria-current", "page");
      else link.removeAttribute("aria-current");
    }
    if (dialog.open) dialog.close();
    frame.removeAttribute("src");
    return;
  }
  const name = current.querySelector("strong").textContent;
  dialog.querySelector("#name").textContent = current.querySelector("small").textContent + "  " + name;
  dialog.querySelector("#open").href = current.href;
  dialog.dataset.mode = view;
  for (const button of modes) button.setAttribute("aria-pressed", button.dataset.view === view);
  sample.hidden = view !== "logo";
  frame.hidden = view === "logo";
  if (view === "logo") {
    inspectLogo(logos[sites.indexOf(current)]);
    frame.removeAttribute("src");
  } else if (frame.src !== current.href) {
    frame.title = name + " website preview";
    frame.src = current.href;
  }
  if (!dialog.open) dialog.showModal();
}

function dismiss() {
  history.replaceState(null, "", collection);
  render();
}

for (const [i, site] of sites.entries()) {
  for (const link of [site, logos[i]]) {
    link.addEventListener("click", event => {
      if (event.metaKey || event.ctrlKey || event.shiftKey || event.altKey) return;
      event.preventDefault();
      preview(visible.indexOf(site), link === site ? "desktop" : "logo");
    });
  }
}
for (const button of modes) {
  button.addEventListener("click", () => preview(index, button.dataset.view));
}
dialog.querySelector(".back").onclick = () => preview(index - 1, dialog.dataset.mode);
dialog.querySelector(".next").onclick = () => preview(index + 1, dialog.dataset.mode);
dialog.querySelector(".close").onclick = dismiss;
dialog.addEventListener("cancel", event => {
  event.preventDefault();
  dismiss();
});
dialog.addEventListener("keydown", event => {
  if (event.key === "ArrowLeft") preview(index - 1, dialog.dataset.mode);
  if (event.key === "ArrowRight") preview(index + 1, dialog.dataset.mode);
});
selectSeries(series.value);
window.addEventListener("hashchange", render);
render();
