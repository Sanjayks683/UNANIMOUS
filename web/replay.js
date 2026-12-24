const byId = id => document.getElementById(id);
const timeline = byId('timeline');
const injection = byId('injection');
const play = byId('play');
const reduced = matchMedia('(prefers-reduced-motion: reduce)');
const singleTitle = byId('title').textContent;
const singleIntro = byId('intro').textContent;
const seconds = tick => (tick * 0.05).toFixed(2) + ' s';
let single;
let pending;
let comparison = {frames: simulatedPair, source: 'RTL simulation'};
let comparing = false;
let run;
let animation;

function stop() {
  cancelAnimationFrame(animation);
  animation = null;
  play.textContent = +timeline.value === run.ticks ? 'Replay incident' : 'Play';
}

function drawLane(output, robot, speed, brake, tick) {
  const gap = gapAt(speed, brake, tick);
  const position = (1 - gap / 12000) * 100;
  const cart = byId(robot);
  cart.style.setProperty('--position', position + '%');
  cart.style.setProperty('--offset', -position + '%');
  cart.classList.toggle('hit', !gap);
  let label = 'Moving';
  if (tick >= brake) label = 'Braking';
  if (tick >= brake + speed) label = 'Stopped';
  byId(output).textContent = gap ? label + ' · ' + gap / 20 + ' cm clear' : 'Impact';
}

function explainPair(tick) {
  const {available, lost} = run;
  if (tick < available.injected) return 'Both runs receive the same fresh readings.';
  const cached = gapAt(available.speed, NEVER, available.injected - 1) / 20;
  if (tick < available.guard) return `All three controllers keep reading ${cached} cm. Only the first monitor still receives raw distances.`;
  if (tick < lost.guard) {
    const raw = gapAt(available.speed, NEVER, tick) / 20;
    return `Three GO votes on ${cached} cm. The first monitor sees ${raw} cm and brakes. The second waits for the timeout.`;
  }
  const delay = (lost.guard - available.guard) * 50;
  const cost = (available.guardGap - lost.guardGap) / 20;
  return `The second monitor brakes after ${lost.age} stale ticks. At ${lost.speed / 10} m/s, waiting ${delay} ms costs ${cost} cm. Zero clearance counts as contact.`;
}

function draw(tick) {
  timeline.value = tick;
  timeline.setAttribute('aria-valuetext', `${(tick * 0.05).toFixed(2)} seconds`);
  byId('time').textContent = `${(tick * 0.05).toFixed(2)} / ${(run.ticks * 0.05).toFixed(2)} s`;
  if (comparing) {
    drawLane('voter', 'first', run.available.speed, run.available.guard, tick);
    drawLane('guard', 'second', run.lost.speed, run.lost.guard, tick);
    for (const button of document.querySelectorAll('.steps button')) {
      button.setAttribute('aria-current', String(+button.value === tick));
    }
  } else {
    drawLane('voter', 'first', run.speed, run.voter, tick);
    drawLane('guard', 'second', run.speed, run.guard, tick);
  }
  const message = comparing ? explainPair(tick) : explain(run, tick);
  if (byId('explanation').textContent !== message) byId('explanation').textContent = message;
}

function setView(log, source, paired) {
  run = log;
  comparing = paired;
  byId('source').textContent = source;
  byId('title').textContent = paired ? 'The last 10 cm' : singleTitle;
  byId('intro').textContent = paired ?
    'Both runs freeze the same reading. Can the monitor still stop in time if it loses the raw distance too?' : singleIntro;
  byId('compare').textContent = paired ? 'Explore a single run' : 'Compare the last 10 cm';
  byId('topLane').textContent = paired ? 'Raw distance available' : 'Majority vote';
  byId('bottomLane').textContent = paired ? 'Raw distance lost' : 'Safety monitor';
  byId('conditions').textContent = paired ?
    `${log.available.speed / 10} m/s · Feed freezes at ${seconds(log.available.injected)}` : '';
  byId('controls').hidden = byId('braking').hidden = paired;
  byId('comparison').hidden = !paired;
  timeline.max = run.ticks;
  draw(run.ticks);
  stop();
}

function outcome(id, name, log) {
  const panel = byId(id);
  panel.className = log.guardGap ? 'safe' : 'danger';
  const heading = document.createElement('strong');
  const result = log.guardGap ? `${log.guardGap / 20} cm clear` : 'Contact at 0 cm';
  heading.textContent = `${name} · ${result}`;
  const votes = [1, 2, 4].filter(bit => log.votes & bit).length;
  const trigger = log.reason === 1 ? 'Distance limit' : 'Timeout';
  panel.replaceChildren(heading, `${votes} GO votes · ${trigger} at ${seconds(log.guard)}`);
}

function showPair() {
  const {frames, source} = comparison;
  const pair = decodePair(...frames);
  outcome('available', 'Raw available', pair.available);
  outcome('lost', 'Raw lost', pair.lost);
  byId('records').textContent = source + '\n' + frames.join('\n');
  const steps = {freeze: pair.available.injected, distance: pair.available.guard,
    timeout: pair.lost.guard, finish: pair.ticks};
  for (const [id, tick] of Object.entries(steps)) {
    const button = byId(id);
    button.value = tick;
    button.onclick = () => { draw(tick); stop(); };
  }
  setView(pair, source, true);
}

byId('compare').onclick = () => {
  if (comparing) show(single.log, single.source);
  else showPair();
};

function show(log, source) {
  single = {log, source};
  setView(log, source, false);
  byId('speed').value = run.speed;
  byId('fault').value = run.fault;
  byId('faultTime').hidden = !run.fault;
  injection.max = Math.max(simulate(run.speed, 0, 0).ticks - 1, run.fault ? run.injected : 0);
  if (run.fault) injection.value = run.injected;
  byId('seconds').textContent = `${(injection.value * 0.05).toFixed(2)} s`;
  injection.setAttribute('aria-valuetext', `${(injection.value * 0.05).toFixed(2)} seconds`);
  const voted = ['A', 'B', 'C'].map((name, i) => `${name} ${run.votes & (4 >> i) ? 'GO' : 'STOP'}`);
  byId('decision').textContent = run.guard === NEVER ? 'No brake before contact.' :
    `${voted.join(' · ')}. Shared sample age ${run.age * 50} ms. Decision stage ${run.cycles} clock cycle (${run.cycles * 20} ns at 50 MHz).`;
  byId('delays').replaceChildren();
  byId('marginNote').textContent = '';
  if (run.guard === NEVER) return;
  const clearance = gapAt(run.speed, NEVER, run.guard) - 5 * run.speed ** 2;
  for (let i = 0; i < 8; i++) {
    const safe = run.mask & (1 << i);
    const cell = document.createElement('span');
    cell.className = safe ? 'safe' : 'danger';
    cell.append(`${50 * i} ms`, document.createElement('br'),
      safe ? `${(clearance - 10 * run.speed * i) / 20} cm` : 'Impact');
    byId('delays').append(cell);
  }
  byId('marginNote').textContent = 'Clearance from the simulated position if braking starts later. Contact counts as impact.';
}

function preview() {
  if (!connect.disabled) statusLine.textContent = '';
  const speed = +byId('speed').value;
  injection.max = simulate(speed, 0, 0).ticks - 1;
  show(simulate(speed, +byId('fault').value, +injection.value), 'Simulation');
}

byId('speed').onchange = () => {
  const speed = +byId('speed').value;
  injection.max = simulate(speed, 0, 0).ticks - 1;
  injection.value = simulate(speed, 0, 0).guard - 2;
  preview();
};
byId('fault').onchange = injection.oninput = preview;
timeline.oninput = () => { draw(+timeline.value); stop(); };
play.onclick = () => {
  if (animation) return stop();
  const firstTick = +timeline.value === run.ticks ? 0 : +timeline.value;
  draw(firstTick);
  const start = performance.now();
  play.textContent = 'Pause';
  let tick = firstTick;
  let due = 0;
  function update(now) {
    const elapsed = Math.max(0, now - start);
    while (tick < run.ticks) {
      const decision = comparing && tick >= run.available.injected && tick <= run.lost.guard;
      let next = Math.min(run.ticks, tick + (reduced.matches && !decision ? 10 : 1));
      if (comparing && tick < run.available.injected) next = Math.min(next, run.available.injected);
      const duration = decision ? 1100 : (next - tick) * 90;
      if (due + duration > elapsed) break;
      due += duration;
      tick = next;
    }
    if (tick !== +timeline.value) draw(tick);
    if (tick === run.ticks) stop();
    else animation = requestAnimationFrame(update);
  }
  animation = requestAnimationFrame(update);
};
document.addEventListener('visibilitychange', () => { if (document.hidden) stop(); });

const statusLine = byId('status');
function loadRecord(source) {
  const frame = byId('frame').value.trim();
  const record = decode(frame);
  const progress = byId('progress');
  if (pending && isPreset(record, 3) && pending.source === source) {
    comparison = {frames: [pending.frame, frame], source: source + 's'};
    pending = null;
    progress.textContent = '';
    showPair();
    statusLine.textContent = 'Both records validated. Replay the comparison above.';
    return;
  }
  if (isPreset(record, 2)) {
    pending = {frame, source};
    progress.textContent = source + ' saved. Tap SW3 alone, then read the second result the same way.';
    comparison = {frames: simulatedPair, source: 'RTL simulation'};
  } else {
    progress.textContent = pending ? 'Pair interrupted. Read both records again using the same input.' : '';
    pending = null;
  }
  show(record, source);
  statusLine.textContent = 'Record loaded. Replay the incident above.';
}
byId('load').onclick = () => {
  try { loadRecord('Imported record'); }
  catch (error) { statusLine.textContent = error.message; }
};

byId('frame').oninput = () => { statusLine.textContent = ''; };
const connect = byId('connect');
connect.hidden = !navigator.serial;
connect.onclick = async () => {
  connect.disabled = byId('load').disabled = byId('frame').disabled = true;
  statusLine.textContent = 'Choose channel C…';
  try {
    const port = await navigator.serial.requestPort({filters: [{usbVendorId: 0x1514, usbProductId: 0x2008}]});
    statusLine.textContent = 'Reading the last completed run…';
    byId('frame').value = await readSerial(port, decode);
    loadRecord('USB record');
  } catch (error) {
    statusLine.textContent = error.name === 'NotFoundError' ? 'Selection cancelled.' : `Read failed. ${error.message}`;
  } finally {
    connect.disabled = byId('load').disabled = byId('frame').disabled = false;
  }
};
preview();
