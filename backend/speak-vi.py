"""One Vietnamese speaker for a sequence of local synthesis requests."""
import base64
import io
import json
from pathlib import Path
import sys
import wave

import numpy as np
from piper_tts import PiperVoice, SynthesisConfig

model = Path(__file__).resolve().parents[1] / '.tools/vi_VN-altotram-medium.onnx'
voice = PiperVoice.load(model)
config = SynthesisConfig(noise_scale=0.45, noise_w_scale=0.45, length_scale=1.04)


def synthesize(text):
    output = io.BytesIO()
    with wave.open(output, 'wb') as audio:
        audio.setnchannels(1)
        audio.setsampwidth(2)
        audio.setframerate(voice.config.sample_rate)
        for index, chunk in enumerate(voice.synthesize(text, syn_config=config)):
            if index:
                audio.writeframesraw(bytes(2 * chunk.sample_rate // 8))
            # Lift quieter syllables while leaving headroom on loud peaks.
            samples = np.tanh(chunk.audio_float_array * 1.65)
            audio.writeframesraw((samples * 32000).astype('<i2').tobytes())
        if not audio.getnframes():
            raise ValueError('Empty audio')
    return base64.b64encode(output.getvalue()).decode('ascii')


for line in sys.stdin:
    try:
        result = synthesize(json.loads(line))
    except Exception:
        result = ''
    print(result, flush=True)
