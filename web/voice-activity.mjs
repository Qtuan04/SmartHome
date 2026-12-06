// One frame contains 60 ms of mono PCM at 16 kHz.
export function createVoiceActivity() {
  let noise = 0.002;
  let consecutive = 0;
  let talking = false;
  let silent = 0;
  let elapsed = 0;
  let speechFrames = 0;
  return samples => {
    let energy = 0;
    for (const sample of samples) energy += sample * sample;
    const rms = Math.sqrt(energy / samples.length);
    // Keep quieter syllables after speech starts without starting on a single click.
    const threshold = talking ? Math.max(0.003, noise * 2) : Math.max(0.005, noise * 2.5);
    const audible = rms > threshold;
    if (!talking) {
      if (!audible) noise = 0.97 * noise + 0.03 * rms;
      consecutive = audible ? consecutive + 1 : 0;
      if (consecutive < 2) return 'idle';
      talking = true;
      speechFrames = consecutive;
      return 'start';
    }
    elapsed++;
    if (audible) speechFrames++;
    silent = audible ? 0 : silent + 1;
    // Give longer utterances more room for pauses, while short commands send sooner.
    const endPause = speechFrames < 50 ? 12 : 16;
    return silent >= endPause || elapsed >= 500 ? 'end' : 'speech';
  };
}
