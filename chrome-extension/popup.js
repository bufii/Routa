// Textos en l'idioma de Chrome (carpeta _locales).
const t = (key, ...values) => chrome.i18n.getMessage(key, values.map(String));
document.documentElement.lang = chrome.i18n.getUILanguage();
const translate = (root) => {
  root.querySelectorAll("[data-msg]").forEach((el) => { el.textContent = t(el.dataset.msg); });
  root.querySelectorAll("[data-msg-label]").forEach((el) => el.setAttribute("aria-label", t(el.dataset.msgLabel)));
};
translate(document);

const container = document.getElementById("tabs");
const statusText = document.getElementById("status");
let current;       // la pestanya que tens davant
let active = [];   // pestanyes amb so modificat

async function hasOffscreen() {
  return (await chrome.runtime.getContexts({ contextTypes: ["OFFSCREEN_DOCUMENT"] })).length > 0;
}

async function send(action, data = {}) {
  const answer = await chrome.runtime.sendMessage({ target: "offscreen", action, ...data });
  if (answer?.error) throw new Error(answer.error);
  active = answer?.tabs ?? [];
}

async function start(settings) {
  const streamId = await chrome.tabCapture.getMediaStreamId({ targetTabId: current.id });
  if (!(await hasOffscreen())) {
    await chrome.offscreen.createDocument({
      url: "offscreen.html", reasons: ["USER_MEDIA"],
      justification: t("offscreenReason"),
    });
  }
  await send("add", { tab: current, streamId, settings });
}

// Els canvis van en ordre: moure la barra de pressa no ha d'iniciar dues captures.
let queue = Promise.resolve();
function change(id, settings) {
  queue = queue.then(async () => {
    if (active.some((tab) => tab.id === id)) await send("set", { id, settings });
    else { await start(settings); render(); }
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

function row(tab) {
  const section = document.getElementById("row").content.cloneNode(true).querySelector("section");
  const $ = (selector) => section.querySelector(selector);
  translate(section);
  const settings = { ...(tab.settings ?? DEFAULTS) };
  section.classList.toggle("current", tab.id === current.id);
  $(".title").textContent = tab.title;
  $(".title").title = tab.title;
  if (tab.icon) $(".icon").src = tab.icon; else $(".icon").hidden = true;
  $("select").append(...Object.entries(STYLES).map(([key, style]) => new Option(t(style.name), key)));
  $("input").setAttribute("aria-label", t("volumeOf", tab.title));
  $(".reset").hidden = !tab.settings;

  const show = () => {
    $("select").value = settings.style;
    $("input").value = settings.volume;
    $("output").textContent = `${Math.round(settings.volume * 100)} %`;
    $(".mute").textContent = settings.muted ? t("muted") : t("mute");
    $(".mute").setAttribute("aria-pressed", settings.muted);
  };
  const update = (values) => { Object.assign(settings, values); show(); change(tab.id, { ...settings }); };
  $("select").addEventListener("change", (e) => update({ style: e.target.value }));
  $("input").addEventListener("input", (e) => update({ volume: Number(e.target.value) }));
  $(".mute").addEventListener("click", () => update({ muted: !settings.muted }));
  $(".reset").addEventListener("click", () => reset(tab.id));
  show();
  return section;
}

function render() {
  const mine = active.find((tab) => tab.id === current.id) ?? current;
  container.replaceChildren(...[mine, ...active.filter((tab) => tab.id !== current.id)].map(row));
}

(async () => {
  const [tab] = await chrome.tabs.query({ active: true, currentWindow: true });
  current = { id: tab.id, title: tab.title || t("thisTab"), icon: tab.favIconUrl };
  if (await hasOffscreen()) await send("list");
  render();
  describe();
})().catch(fail);
