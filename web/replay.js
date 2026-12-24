const byId = id => document.getElementById(id);
const timeline = byId('timeline');
const injection = byId('injection');
const play = byId('play');
const reduced = matchMedia('(prefers-reduced-motion: reduce)');
const causes = ['No brake before contact', 'Distance or majority vote', 'Repeated shared sample', 'Raw sensor timeout'];
let run;
let animation;

function stop() {
  cancelAnimationFrame(animation);
  animation = null;
  play.textContent = +timeline.value === run.ticks ? 'Replay incident' : 'Play';
}

function draw(tick) {
  timeline.value = tick;
  timeline.setAttribute('aria-valuetext', `${(tick * 0.05).toFixed(2)} seconds`);
  byId('time').textContent = `${(tick * 0.05).toFixed(2)} / ${(run.ticks * 0.05).toFixed(2)} s`;
  for (const [lane, robot] of [['voter', 'first'], ['guard', 'second']]) {
    const gap = gapAt(run.speed, run[lane], tick);
    const position = (1 - gap / 12000) * 100;
    const cart = byId(robot);
    cart.style.setProperty('--position', `${position}%`);
    cart.style.setProperty('--offset', `${-position}%`);
    cart.classList.toggle('hit', !gap);
    let label = 'Moving';
    if (tick >= run[lane]) label = 'Braking';
    if (tick >= run[lane] + run.speed) label = 'Stopped';
    byId(lane).textContent = gap ? `${label} · ${gap / 20} cm clear` : 'Impact';
  }
  let message = 'The robots are receiving new samples.';
  if (tick >= run.injected) {
    message = ['', 'Only A has an old reading.', 'All three controllers receive the same frozen reading.',
      'The raw sensor stopped. The monitor is waiting for its timeout.'][run.fault];
  }
  if (tick >= run.guard) {
    const count = run.votes.toString(2).split('1').length - 1;
    message = `${count} of 3 voted GO when the monitor braked at ${(run.guard * 0.05).toFixed(2)} s. ${causes[run.reason]}.`;
    if (!run.guardGap && tick === run.ticks) message += ' The brake came too late.';
  } else if (tick === run.ticks) message = 'The robot hit the barrier before the timeout.';
  if (byId('explanation').textContent !== message) byId('explanation').textContent = message;
}

function show(log, source) {
  run = log;
  byId('source').textContent = source;
  byId('speed').value = run.speed;
  byId('fault').value = run.fault;
  byId('faultTime').hidden = !run.fault;
  injection.max = Math.max(simulate(run.speed, 0, 0).ticks - 1, run.fault ? run.injected : 0);
  if (run.fault) injection.value = run.injected;
  byId('seconds').textContent = `${(injection.value * 0.05).toFixed(2)} s`;
  injection.setAttribute('aria-valuetext', `${(injection.value * 0.05).toFixed(2)} seconds`);
  timeline.max = run.ticks;
  draw(run.ticks);
  stop();
  const voted = ['A', 'B', 'C'].map((name, i) => `${name} ${run.votes & (4 >> i) ? 'GO' : 'STOP'}`);
  byId('decision').textContent = run.guard === NEVER ? causes[0] :
    `${voted.join(' · ')}. Sample age ${run.age * 50} ms. Decision ${run.cycles} clock cycle (${run.cycles * 20} ns at 50 MHz).`;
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
  byId('marginNote').textContent = 'Predicted clearance if the supervised robot delays braking. Contact counts as impact.';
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
timeline.oninput = () => { stop(); draw(+timeline.value); };
play.onclick = () => {
  if (animation) return stop();
  const firstTick = +timeline.value === run.ticks ? 0 : +timeline.value;
  draw(firstTick);
  const start = performance.now();
  play.textContent = 'Pause';
  function update(now) {
    const interval = reduced.matches ? 10 : 1;
    const elapsed = Math.floor(Math.max(0, now - start) / (90 * interval)) * interval;
    const tick = Math.min(run.ticks, firstTick + elapsed);
    if (tick !== +timeline.value) draw(tick);
    if (tick === run.ticks) stop();
    else animation = requestAnimationFrame(update);
  }
  animation = requestAnimationFrame(update);
};
document.addEventListener('visibilitychange', () => { if (document.hidden) stop(); });

const statusLine = byId('status');
function loadRecord(source) {
  const record = decode(byId('frame').value.trim());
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
