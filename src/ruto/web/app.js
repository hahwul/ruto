"use strict";

const target = document.querySelector("#target");
const tools = document.querySelector("#tools");
const reset = document.querySelector("#reset");
const plan = document.querySelector("#plan");
const preview = document.querySelector("#preview");
const graph = document.querySelector("#graph");

function element(tag, text) {
  const node = document.createElement(tag);
  if (text !== undefined) node.textContent = text;
  return node;
}

function init(data) {
  for (const name of data.targets) target.add(new Option(name, name));
  target.value = data.target;
  target.disabled = false;
  target.onchange = update;
  document.querySelector("#os").textContent = "Host OS · " + data.os;
  const detected = new Set(data.detected);
  for (const name of data.tools) {
    const label = element("label");
    const input = element("input");
    input.type = "checkbox";
    input.value = name;
    input.checked = input.defaultChecked = detected.has(name);
    label.append(input, name);
    tools.append(label);
  }
  if (!data.tools.length) tools.append(element("p", "No executables declared."));
  tools.onchange = update;
  reset.disabled = !data.tools.length;
  reset.onclick = () => {
    for (const input of tools.querySelectorAll("input")) input.checked = input.defaultChecked;
    update();
  };
}

// Expand only blocked prerequisites, visiting shared subgraphs once per explanation.
function explain(route, routes, body) {
  const pending = new Set(route.dependencies);
  for (const name of pending) {
    if (routes[name].some(candidate => !candidate.blockers.length)) continue;
    for (const child of routes[name]) {
      body.append(element("p", `→ ${child.label} (${child.location}) · ${child.blockers.join(", ")}`));
      for (const dep of child.dependencies) pending.add(dep);
    }
  }
}

function candidate(route, index, routes, open, winner) {
  const status = route.selected ? "Selected" : route.blockers.length ? "Blocked" : "Available";
  const details = element("details");
  details.className = status.toLowerCase();
  details.dataset.location = route.location;
  const summary = element("summary");
  summary.append(element("b", status), element("span", "#" + (index + 1)), element("code", route.label));
  if (route.dependencies.length) summary.append(element("p", "Requires → " + route.edges.join(", ")));
  if (route.blockers.length) summary.append(element("p", route.blockers.join(", ")));
  details.append(summary);

  // Build traces on demand so a long blocked chain stays cheap to display.
  details.ontoggle = () => {
    if (!details.open || details.childElementCount > 1) return;
    const body = element("div");
    body.append(element("code", route.location));
    if (route.selected) body.append(element("p", "First candidate with all conditions and prerequisites satisfied."));
    else if (!route.blockers.length) {
      const reason = winner >= 0 ? `Candidate #${winner + 1} matched first.` : "No selected route needs this task.";
      body.append(element("p", "Runnable. " + reason));
    }
    if (route.tools.length) body.append(element("p", "Simulated tools required · " + route.tools.join(", ")));
    if (route.os) body.append(element("p", "Required OS · " + route.os));
    if (route.files.length) body.append(element("p", "Project files required · " + route.files.join(", ")));
    if (route.check) body.append(element("p", "State check · " + route.check));
    route.dependencies.forEach((name, i) => {
      const link = element("a", "Inspect " + route.edges[i]);
      link.href = "#task-" + name;
      body.append(link, " ");
    });
    if (route.blockers.length) explain(route, routes, body);
    details.append(body);
  };
  details.open = open.has(route.location);
  return details;
}

function render(data) {
  plan.textContent = data.error || data.steps.join(" → ") || "No runnable route. Change the tools or target to try again.";
  plan.classList.toggle("empty", !data.steps?.length);
  document.querySelector("#command").textContent = data.command;
  const open = new Set([...graph.querySelectorAll("details[open]")].map(node => node.dataset.location));
  graph.replaceChildren();
  document.querySelector("#dependencies").hidden = !data.graph;
  if (data.graph) {
    for (const name of [data.target, ...Object.keys(data.graph).filter(key => key !== data.target)]) {
      const group = element("article");
      group.id = "task-" + name;
      group.append(element("h3", name));
      const winner = data.graph[name].findIndex(route => route.selected);
      data.graph[name].forEach((route, i) => group.append(candidate(route, i, data.graph, open, winner)));
      graph.append(group);
    }
  }
  preview.hidden = false;
}

let revision = 0;
async function update() {
  const current = ++revision;
  const params = new URLSearchParams();
  if (!target.disabled) {
    params.set("target", target.value);
    for (const input of tools.querySelectorAll(":checked")) params.append("tool", input.value);
  }
  try {
    const response = await fetch("plan?" + params);
    if (!response.ok) throw new Error(response.status);
    const data = await response.json();
    if (current !== revision) return;
    if (target.disabled) init(data);
    render(data);
  } catch {
    if (current !== revision) return;
    preview.hidden = true;
    plan.textContent = "Preview unavailable. Check that ruto --web is still running.";
  }
}

update();
