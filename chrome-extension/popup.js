// Textos en l'idioma de Chrome (carpeta _locales).
const t = (key, ...values) => chrome.i18n.getMessage(key, values.map(String));
document.documentElement.lang = chrome.i18n.getUILanguage();
const translate = (root) => {
  root.querySelectorAll("[data-msg]").forEach((el) => { el.textContent = t(el.dataset.msg); });
  root.querySelectorAll("[data-msg-label]").forEach((el) => el.setAttribute("aria-label", t(el.dataset.msgLabel)));
};
translate(document);

// Icones dels estils, com les de l'equalitzador de l'app.
const STYLE_ICONS = {
  normal: '<circle cx="12" cy="12" r="7"/><path d="M12 12l3-3"/>',
  voice: '<circle cx="10" cy="9" r="3"/><path d="M4.5 19a5.5 5.5 0 0 1 11 0M17 7a4 4 0 0 1 0 5M19.5 5a7 7 0 0 1 0 9"/>',
  bass: '<path d="M4 10h3l4-3v10l-4-3H4z"/><path d="M14.5 9a4 4 0 0 1 0 6M17 6.5a7.5 7.5 0 0 1 0 11"/>',
  soft: '<path d="M18 6c-6 0-11 4-11 11M18 6c0 6-4 11-11 11M9 15l-4 4"/>',
};

const container = document.getElementById("tabs");
const others = document.getElementById("others");
const othersTitle = document.getElementById("others-title");
const statusText = document.getElementById("status");
let current;       // la pestanya que tens davant
let windowTabs = []; // totes les pestanyes de la finestra
let active = [];   // pestanyes amb so modificat

async function hasOffscreen() {
  return (await chrome.runtime.getContexts({ contextTypes: ["OFFSCREEN_DOCUMENT"] })).length > 0;
}

async function send(action, data = {}) {
  const answer = await chrome.runtime.sendMessage({ target: "offscreen", action, ...data });
  if (answer?.error) throw new Error(answer.error);
  active = answer?.tabs ?? [];
}

async function start(tab, settings) {
  const streamId = await chrome.tabCapture.getMediaStreamId({ targetTabId: tab.id });
  if (!(await hasOffscreen())) {
    await chrome.offscreen.createDocument({
      url: "offscreen.html", reasons: ["USER_MEDIA"], justification: t("offscreenReason"),
    });
  }
  await send("add", { tab, streamId, settings });
}

// Els canvis van en ordre: moure la barra de pressa no ha d'iniciar dues captures.
let queue = Promise.resolve();
function change(tab, settings) {
  queue = queue.then(async () => {
    if (active.some((a) => a.id === tab.id)) await send("set", { id: tab.id, settings });
    else { await start(tab, settings); render(); }
    describe();
  }).catch(fail);
}

function reset(id) {
  queue = queue.then(async () => { await send("remove", { id }); render(); describe(); }).catch(fail);
}

function fail(error) {
  console.error(error);
  statusText.textContent = t("cannotControl");
}

function describe() {
  statusText.textContent = active.length === 0 ? t("noneModified")
    : active.length === 1 ? t("oneModified") : t("manyModified", active.length);
}

function fill(el, tab) {
  const $ = (selector) => el.querySelector(selector);
  translate(el);
  $(".title").textContent = tab.title;
  $(".title").title = tab.title;
  if (tab.icon) $(".favicon").src = tab.icon;
  else $(".favicon").classList.add("empty");
  $(".playing").hidden = !tab.audible;
  return $;
}

function card(tab) {
  const section = document.getElementById("card").content.cloneNode(true).querySelector("section");
  const $ = fill(section, tab);
  const settings = { ...(tab.settings ?? DEFAULTS) };
  section.classList.toggle("current", tab.id === current.id);

  const styleButtons = Object.entries(STYLES).map(([key, style]) => {
    const button = document.createElement("button");
    button.type = "button";
    button.className = "style";
    button.setAttribute("role", "radio");
    button.innerHTML = `<span class="dot"><svg viewBox="0 0 24 24" aria-hidden="true">${STYLE_ICONS[key]}</svg></span>`;
    const label = document.createElement("span");
    label.textContent = t(style.name);
    button.append(label);
    button.addEventListener("click", () => update({ style: key }));
    button.dataset.style = key;
    return button;
  });
  $(".styles").setAttribute("aria-label", t("style"));
  $(".styles").append(...styleButtons);
  $("input").setAttribute("aria-label", t("volumeOf", tab.title));
  $(".reset").hidden = !tab.settings;

  const show = () => {
    const input = $("input");
    input.value = settings.volume;
    input.style.setProperty("--fill", `${(settings.volume / 3) * 100}%`);
    $("output").textContent = `${Math.round(settings.volume * 100)} %`;
    $(".mute").setAttribute("aria-pressed", settings.muted);
    $(".mute").setAttribute("aria-label", settings.muted ? t("muted") : t("mute"));
    $(".mute").title = settings.muted ? t("muted") : t("mute");
    section.classList.toggle("muted", settings.muted);
    styleButtons.forEach((b) => b.setAttribute("aria-checked", b.dataset.style === settings.style));
  };
  const update = (values) => { Object.assign(settings, values); show(); change(tab, { ...settings }); };
  $("input").addEventListener("input", (e) => update({ volume: Number(e.target.value) }));
  $(".mute").addEventListener("click", () => update({ muted: !settings.muted }));
  $(".reset").addEventListener("click", () => reset(tab.id));
  show();
  return section;
}

function row(tab) {
  const div = document.getElementById("row").content.cloneNode(true).querySelector(".row");
  const $ = fill(div, tab);
  $(".go").addEventListener("click", async () => {
    await chrome.tabs.update(tab.id, { active: true });
    await chrome.windows.update(tab.windowId, { focused: true });
    window.close();
  });
  $(".go").title = t("goToTabHint");
  return div;
}

function render() {
  const info = new Map(windowTabs.map((tab) => [tab.id, tab]));
  const merged = (a) => ({ ...info.get(a.id), ...a, audible: info.get(a.id)?.audible });
  const adjusted = active.map(merged);
  const mine = adjusted.find((a) => a.id === current.id) ?? current;
  const cards = [mine, ...adjusted.filter((a) => a.id !== current.id)];
  container.replaceChildren(...cards.map(card));

  const shown = new Set(cards.map((c) => c.id));
  const rest = windowTabs.filter((tab) => !shown.has(tab.id))
    .sort((a, b) => Number(b.audible) - Number(a.audible));
  others.replaceChildren(...rest.map(row));
  othersTitle.hidden = rest.length === 0;
}

const simple = (tab) => ({
  id: tab.id, windowId: tab.windowId, title: tab.title || t("thisTab"),
  icon: tab.favIconUrl, audible: tab.audible,
});

(async () => {
  const tabs = await chrome.tabs.query({ currentWindow: true });
  windowTabs = tabs.filter((tab) => !tab.url?.startsWith("chrome://")).map(simple);
  const here = tabs.find((tab) => tab.active);
  current = simple(here);
  if (!windowTabs.some((tab) => tab.id === current.id)) windowTabs.unshift(current);
  if (await hasOffscreen()) await send("list");
  render();
  describe();
})().catch(fail);
