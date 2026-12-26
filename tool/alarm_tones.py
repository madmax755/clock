"""Generate two original, looping non-musical alarm alerts (mono PCM)."""
import math
from pathlib import Path
import struct
import wave

ROOT = Path(__file__).resolve().parent.parent
RATE = 24000


def tone(t, hz):
    return math.sin(math.tau * t * hz)


def dawn(t):
    # A resonant glass ping with a long exponential decay.
    t %= 2.0
    strike = (1 - math.exp(-120 * t)) * math.exp(-2.6 * t)
    return strike * (0.62 * tone(t, 805) + 0.17 * tone(t, 1691) + 0.1 * tone(t, 2386))


def pulse(t):
    # Three short electronic beeps, then a pause.
    if t % 1.5 > 0.75:
        return 0
    t %= 0.25
    envelope = max(0, min(1, t * 90, (0.15 - t) * 75))
    return envelope * (0.62 * tone(t, 920) + 0.11 * tone(t, 1840))


for sound in (dawn, pulse):
    data = b''.join(struct.pack('<h', round(sound(i / RATE) * 32767)) for i in range(6 * RATE))
    for folder in ('android/app/src/main/res/raw', 'ios/Runner'):
        with wave.open(str(ROOT / folder / (sound.__name__ + '.wav')), 'wb') as output:
            output.setparams((1, 2, RATE, 0, 'NONE', 'not compressed'))
            output.writeframes(data)
