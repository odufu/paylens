import 'package:flutter/services.dart';

void playBonusCelebrationSound() {
  HapticFeedback.heavyImpact();
  SystemSound.play(SystemSoundType.click);
}
