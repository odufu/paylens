import 'package:flutter/services.dart';
import 'package:web/web.dart' as web;

void playBonusCelebrationSound() {
  HapticFeedback.heavyImpact();
  try {
    final ctx = web.AudioContext();
    final now = ctx.currentTime;
    const notes = <double>[523.25, 659.25, 783.99, 1046.50]; // C5, E5, G5, C6
    for (var i = 0; i < notes.length; i++) {
      final osc = ctx.createOscillator();
      final gain = ctx.createGain();
      osc.type = 'triangle';
      final start = now + i * 0.095;
      osc.frequency.setValueAtTime(notes[i], start);
      gain.gain.setValueAtTime(0.001, start);
      gain.gain.exponentialRampToValueAtTime(0.18, start + 0.025);
      gain.gain.exponentialRampToValueAtTime(0.001, start + 0.42);
      osc.connect(gain);
      gain.connect(ctx.destination);
      osc.start(start);
      osc.stop(start + 0.44);
    }
  } catch (_) {
    SystemSound.play(SystemSoundType.click);
  }
}
