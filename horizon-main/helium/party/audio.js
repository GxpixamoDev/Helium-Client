export class Voice {
  constructor(transmit) {
    this.transmit = transmit;
    this.next = new Map();
    this.speakers = new Map();
    this.volumes = new Map();
    this.muted = false;
    this.generation = 0;
  }
  async listen() {
    this.context ??= new AudioContext({
      sampleRate: 16000,
      latencyHint: "interactive",
    });
    await this.context.resume();
  }
  async enable() {
    const generation = ++this.generation;
    await this.listen();
    const stream = await navigator.mediaDevices.getUserMedia({
      audio: {
        channelCount: 1,
        echoCancellation: true,
        noiseSuppression: true,
      },
    });
    if (generation !== this.generation) {
      stream.getTracks().forEach((t) => t.stop());
      return;
    }
    this.stream = stream;
    try {
      this.worklet ??= this.context.audioWorklet.addModule("/microphone.js");
      await this.worklet;
      if (generation !== this.generation) return;
      this.source = this.context.createMediaStreamSource(stream);
      this.encoder = new AudioWorkletNode(this.context, "helium-microphone");
      this.encoder.port.onmessage = (event) => {
        if (this.stream === stream) this.transmit(event.data);
      };
      this.source.connect(this.encoder);
      // The processor's output is silence. Connecting it keeps capture clocked.
      this.encoder.connect(this.context.destination);
    } catch (error) {
      this.disable();
      throw error;
    }
  }
  disable() {
    this.generation++;
    this.source?.disconnect();
    this.encoder?.disconnect();
    this.stream?.getTracks().forEach((t) => t.stop());
    this.encoder = this.source = this.stream = null;
  }
  setVolume(id, value) {
    this.volumes.set(id, value);
    const speaker = this.speakers.get(id);
    if (speaker) speaker.gain.value = this.muted ? 0 : value;
  }
  setMuted(muted) {
    this.muted = muted;
    for (const [id, speaker] of this.speakers)
      speaker.gain.value = muted ? 0 : (this.volumes.get(id) ?? 1);
  }
  keepSpeakers(ids) {
    for (const id of new Set([
      ...this.speakers.keys(),
      ...this.volumes.keys(),
    ])) {
      if (ids.has(id)) continue;
      this.speakers.get(id)?.disconnect();
      this.speakers.delete(id);
      this.volumes.delete(id);
      this.next.delete(id);
    }
  }
  play(frame) {
    if (
      this.muted ||
      !this.context ||
      frame.byteLength !== (this.nearby ? 1283 : 1282)
    )
      return;
    const view = new DataView(frame);
    const id = view.getUint16(0, true);
    const volume = this.volumes.get(id);
    if (volume === undefined || volume === 0) return;
    let speaker = this.speakers.get(id);
    if (!speaker) {
      speaker = this.context.createGain();
      speaker.gain.value = volume;
      speaker.connect(this.context.destination);
      this.speakers.set(id, speaker);
    }
    const now = this.context.currentTime;
    const at = Math.max(now + 0.005, this.next.get(id) || now + 0.06);
    if (at - now > 0.25) return;
    const buf = this.context.createBuffer(1, 640, 16000);
    const channel = buf.getChannelData(0);
    const attenuation = this.nearby ? view.getUint8(1282) / 255 : 1;
    for (let n = 0; n < 640; n++)
      channel[n] = (view.getInt16(2 + n * 2, true) / 32768) * attenuation;
    const source = this.context.createBufferSource();
    source.buffer = buf;
    source.connect(speaker);
    source.start(at);
    this.next.set(id, at + buf.duration);
  }
}
