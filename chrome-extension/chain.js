// Cadena de so d'una pestanya: estil → volum → limitador.
// Els mateixos estils que Sources/Apps.swift. El nom de cada estil és a _locales.
const STYLES = {
  normal: { name: "styleNormal", bands: [] },
  voice: { name: "styleVoice", bands: [["lowshelf", 150, -5, 0.7], ["peaking", 3000, 4, 0.9]] },
  bass: { name: "styleBass", bands: [["lowshelf", 100, 5, 0.7]] },
  soft: { name: "styleSoft", bands: [["peaking", 3500, -3, 0.8], ["highshelf", 8000, -5, 0.7]] },
};
const DEFAULTS = { volume: 1, muted: false, style: "normal" };

class Chain {
  constructor(context, source) {
    this.context = context;
    this.source = source;
    this.gain = context.createGain();
    this.limiter = new DynamicsCompressorNode(context, {
      threshold: -3, knee: 0, ratio: 20, attack: 0.002, release: 0.15,
    });
    // El compressor de Chrome apuja el resultat 0,6 × 2,85 dB pel seu compte: ho desfem.
    this.trim = new GainNode(context, { gain: 10 ** (-1.71 / 20) });
    this.limiter.connect(this.trim).connect(context.destination);
    this.filters = [];
    this.settings = { ...DEFAULTS };
    this.wire();
  }

  apply(settings) {
    const restyle = settings.style !== this.settings.style;
    this.settings = { ...settings };
    if (restyle) this.wire();
    this.gain.gain.setTargetAtTime(settings.muted ? 0 : settings.volume, this.context.currentTime, 0.02);
    this.limit(settings.volume > 1 || settings.style !== "normal");
  }

  wire() {
    [this.source, ...this.filters].forEach((node) => node.disconnect());
    const bands = (STYLES[this.settings.style] ?? STYLES.normal).bands;
    this.filters = bands.map(([type, frequency, gain, Q]) =>
      new BiquadFilterNode(this.context, { type, frequency, gain, Q }));
    const nodes = [this.source, ...this.filters, this.gain];
    nodes.slice(1).forEach((node, i) => nodes[i].connect(node));
    this.limit(false);
  }

  // Sense canvis que puguin saturar, el so no passa pel limitador.
  limit(on) {
    this.gain.disconnect();
    if (on) this.gain.connect(this.limiter);
    else this.gain.connect(this.context.destination);
  }
}
