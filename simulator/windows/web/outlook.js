import { Board, CANVAS, HEARTBEAT_MS } from './boop-simulator.js';
import { AgendaSign, notificationBank } from './crew-agenda.js';

const el = id => document.getElementById(id);
const settings = el('options'), canvas = el('board'), context = canvas.getContext('2d', {alpha:false, willReadFrequently:true});
const status = text => { if (el('status').textContent !== text) el('status').textContent = text; };
const ready = window.pywebview?.api?.tick ? Promise.resolve() :
  new Promise(resolve => window.addEventListener('pywebviewready', resolve, {once:true}));

async function run() {
  const [board, index, bytes] = await Promise.all([
    Board.make(), fetch('notifications.json').then(r => r.json()),
    fetch('notifications.bin').then(r => r.arrayBuffer()), ready,
  ]);
  const host = window.pywebview.api;
  const state = {agendaAllowed:false, backlight:255, agendaVolume:0, live:{}, moments:new Map(),
    reduced:matchMedia('(prefers-reduced-motion: reduce)')};
  const sign = new AgendaSign(state, message => {
    const opened = 'agendaOpen' in message;
    host.acknowledge(opened ? message.agendaOpen : message.agendaSeen, opened).then(ok => {
      if (opened && !ok) status('Open Outlook to check this alert.');
    }).catch(() => status('Connection interrupted.'));
  }, window.SlimeSFX.render);
  sign.voices = notificationBank(index, bytes);
  board.awake = true;
  board.pace = 33;
  // This host has no agent or voice-card audio. Schedule the complete sign
  // in one Web Audio buffer. Its duration must not depend on the frame rate.
  let sound, playing;
  function stopSound() {
    if (playing) playing.stop();
    playing = null;
  }
  function play(now) {
    if (playing && (playing.token !== sign.token || !sign.allowed(now))) stopSound();
    if (!sign.cue || sound?.state !== 'running') return;
    // Include room for the chime, gap and the selected local take.
    const length = 22050 + 2 * (sign.cue.voice?.pcm.length || 0);
    const buffer = sign.buffer(now, sound, length, 22050);
    if (!buffer) return;
    stopSound();
    const line = playing = sound.createBufferSource();
    line.token = sign.token;
    line.buffer = buffer;
    line.connect(sound.destination);
    line.onended = () => { if (playing === line) playing = null; };
    line.start();
  }
  board.addEventListener('frame', event => {
    context.putImageData(event.detail, 0, 0);
    const now = performance.now();
    sign.draw(context, now);
    play(now);
  });
  board.addEventListener('parts', e => { state.backlight = e.detail.backlight; });
  board.power(true);
  const heartbeat = () => board.send({t:'state',base:'idle',busy:0,act:'idle',vol:0,
    mood:'calm',when:['day']});
  heartbeat();
  setInterval(heartbeat, HEARTBEAT_MS);

  let generation = 0, updating = false, connected = false, touching = false;
  function silence() {
    state.agendaVolume = 0;
    sign.cue = null;
    stopSound();
    sound?.suspend();
  }
  function audio() {
    if (el('mute').checked || document.hidden || settings.open || !connected) return silence();
    state.agendaVolume = 6;
    sound ??= new AudioContext();
    sound.resume().catch(() => status('Tap Boop to enable sound.'));
  }
  function hide() {
    ++generation;
    sign.offer(null);
    state.agendaAllowed = false;
    silence();
  }
  async function tick() {
    if (updating || !connected) return;
    const version = generation;
    updating = true;
    try {
      const {card, status:label} = await host.tick(!document.hidden);
      if (version !== generation) return;
      status(label);
      state.agendaAllowed = !settings.open && !document.hidden && label !== 'Paused';
      if (!state.agendaAllowed) {
        sign.offer(null);
        silence();
        return;
      }
      if (!el('mute').checked && !state.agendaVolume) audio();
      sign.offer(card);
    } catch {
      hide();
      status('Connection interrupted.');
    } finally { updating = false; }
  }

  canvas.addEventListener('pointerdown', e => {
    if (e.button !== 0 || !e.isPrimary) return;
    const rect = canvas.getBoundingClientRect();
    const x = (e.clientX - rect.left) / rect.width, y = (e.clientY - rect.top) / rect.height;
    if (sign.touch(x * canvas.width, y * canvas.height)) return;
    if (sound?.state !== 'running') audio();
    canvas.setPointerCapture(e.pointerId);
    board.touch(x * CANVAS[0], y * CANVAS[1]);
    touching = true;
  });
  canvas.addEventListener('lostpointercapture', () => {
    if (touching) board.release();
    touching = false;
  });

  function gates() {
    const mail = document.querySelector('input[value=mail]').checked;
    el('registration').hidden = el('provider').value !== 'graph';
    el('explicit').disabled = !mail || !el('swearing').checked || !el('speak').checked;
    if (el('explicit').disabled) el('explicit').checked = false;
    el('title').disabled = !el('speak').checked;
  }
  let prior;
  function openSettings() {
    hide();
    el('hint').textContent = '';
    el('disconnect').disabled = !connected;
    el('connect').textContent = connected ? 'Reconnect' : 'Connect';
    prior = [...el('config').elements].map(input => [input, input.value, input.checked]);
    gates();
    settings.showModal();
  }
  el('config').onchange = gates;
  el('settings').onclick = openSettings;
  el('mute').onchange = audio;
  document.addEventListener('visibilitychange', () => { hide(); tick(); });
  el('close').onclick = () => settings.close();
  settings.onclose = () => {
    for (const [input, value, checked] of prior || []) {
      if (input.matches('input,select')) { input.value = value; input.checked = checked; }
    }
    gates();
    audio();
    tick();
  };
  el('disconnect').onclick = async () => {
    connected = false;
    hide();
    await host.disconnect();
    prior = null;
    el('config').reset();
    settings.close();
    status('Disconnected');
  };
  el('config').onsubmit = async e => {
    e.preventDefault();
    const sources = [...document.querySelectorAll('input[name=source]:checked')].map(c => c.value);
    if (!sources.length) { el('hint').textContent = 'Choose at least one source.'; return; }
    const mode = el('provider').value, client = el('client').value.trim();
    if (mode === 'graph' && !/^[a-f0-9]{8}(-[a-f0-9]{4}){3}-[a-f0-9]{12}$/i.test(client)) {
      el('hint').textContent = 'Enter the application ID from Microsoft Entra.'; return;
    }
    const options = {speak:el('speak').checked, title:el('title').value,
      swearing:el('swearing').checked, explicit:el('explicit').checked};
    if (!el('mute').checked) { sound ??= new AudioContext(); sound.resume(); }
    el('connect').disabled = true;
    try {
      if (!await host.connect(mode, sources, client, options)) throw Error();
      connected = true;
      prior = null;
      settings.close();
    } catch { el('hint').textContent = 'Couldn’t connect. Check your settings.'; }
    finally { el('connect').disabled = false; }
  };
  setInterval(tick, 750);
  openSettings();
}

run().catch(() => status('Boop couldn’t start. Check WebView2 and the simulator files.'));
