"""Decode a bounded Opus utterance and match Vietnamese read-only queries."""
import base64
import json
import sys
from pathlib import Path

import av
import vosk

vosk.SetLogLevel(-1)
model = vosk.Model(str(Path(__file__).resolve().parents[1] / '.tools/vosk-model-small-vn-0.4'))
phrases = [
    'nhiệt độ trong nhà bao nhiêu', 'độ ẩm hiện tại là bao nhiêu',
    'báo cáo tình trạng ngôi nhà', 'xin chào', '[unk]',
]
recognizer = vosk.KaldiRecognizer(model, 16000, json.dumps(phrases, ensure_ascii=False))
recognizer.SetWords(True)
decoder = av.CodecContext.create('opus', 'r')
decoder.sample_rate = 48000
decoder.layout = 'mono'
resampler = av.AudioResampler(format='s16', layout='mono', rate=16000)
for packet in json.load(sys.stdin):
    for frame in decoder.decode(av.Packet(base64.b64decode(packet))):
        for mono in resampler.resample(frame):
            recognizer.AcceptWaveform(bytes(mono.planes[0])[:mono.samples * 2])
words = json.loads(recognizer.FinalResult()).get('result', [])
print(json.dumps([w['word'] for w in words if w['conf'] >= 0.55]))
