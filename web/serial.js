// The transmitter repeats each line, so attaching mid-frame is normal.
async function readSerial(port, validate, timeoutMs = 6000) {
  await port.open({baudRate: 115200});
  let reader;
  let timeout;
  try {
    if (!port.readable) throw new Error('Channel unavailable. Reconnect the board.');
    reader = port.readable.getReader();
    timeout = setTimeout(() => reader.cancel().catch(() => {}), timeoutMs);
    const decoder = new TextDecoder();
    let buffer = '';
    let lastError;
    while (true) {
      const {value, done} = await reader.read();
      if (done) throw lastError ?? new Error('No complete record. Finish a run and check channel C.');
      const lines = (buffer + decoder.decode(value)).split('\n');
      buffer = lines.pop().slice(-35);
      for (const line of lines) {
        const frame = line.match(/@[0-9A-F]{34}$/)?.[0];
        if (!frame) continue;
        try {
          validate(frame);
        } catch (error) {
          // Retry transmission errors. Preserve valid but unexpected board data for inspection.
          if (error.name === 'ChecksumError') {
            lastError = error;
            continue;
          }
        }
        return frame;
      }
    }
  } finally {
    clearTimeout(timeout);
    reader?.releaseLock();
    await port.close();
  }
}

if (typeof module !== 'undefined') module.exports = {readSerial};
