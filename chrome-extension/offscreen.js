// Pàgina invisible que processa el so de les pestanyes mentre el menú és tancat.
const tabs = new Map(); // id de pestanya → { title, icon, chain, stream, context }

function list() {
  return [...tabs].map(([id, t]) => ({ id, title: t.title, icon: t.icon, settings: t.chain.settings }));
}

function remove(id) {
  const tab = tabs.get(id);
  if (!tab) return;
  tabs.delete(id);
  tab.stream.getTracks().forEach((track) => track.stop()); // Chrome torna a reproduir-la normalment
  tab.context.close();
  if (tabs.size === 0) setTimeout(() => { if (tabs.size === 0) window.close(); }, 500);
}

async function add({ tab, streamId, settings }) {
  remove(tab.id);
  const stream = await navigator.mediaDevices.getUserMedia({
    audio: { mandatory: { chromeMediaSource: "tab", chromeMediaSourceId: streamId } },
  });
  const context = new AudioContext();
  const chain = new Chain(context, context.createMediaStreamSource(stream));
  tabs.set(tab.id, { title: tab.title, icon: tab.icon, chain, stream, context });
  chain.apply(settings);
  stream.getAudioTracks()[0].addEventListener("ended", () => {
    if (tabs.get(tab.id)?.stream === stream) remove(tab.id);
  });
}

const actions = {
  list: () => {},
  add,
  set: ({ id, settings }) => tabs.get(id)?.chain.apply(settings),
  remove: ({ id }) => remove(id),
};

chrome.runtime.onMessage.addListener((message, sender, reply) => {
  if (message.target !== "offscreen" || sender.id !== chrome.runtime.id || !(message.action in actions)) return;
  Promise.resolve()
    .then(() => actions[message.action](message))
    .then(() => reply({ tabs: list() }), (error) => reply({ error: String(error), tabs: list() }));
  return true;
});
