import korgnano.*;

Kontrol2 k;

int currentLED = 0;
int totalLEDs = 30; // 24 group buttons + 6 transport LEDs
int lastSwitchTime = 0;
int intervalMs = 300;

void setup() {
  size(400, 200);
  k = new Kontrol2();
  k.autoLED(true); // switch device to External LED mode
  textAlign(CENTER, CENTER);
  textSize(18);
}

void draw() {
  background(20);

  if (millis() - lastSwitchTime > intervalMs) {
    turnOffAll();
    turnOnLED(currentLED);
    currentLED = (currentLED + 1) % totalLEDs;
    lastSwitchTime = millis();
  }

  fill(200);
  text("LED " + currentLED + " / " + totalLEDs, width/2, height/2);
}

void turnOffAll() {
  for (int i = 1; i <= 8; i++) {
    k.setSoloLED(i, false);
    k.setMuteLED(i, false);
    k.setRecordLED(i, false);
  }
  k.setCycleLED(false);
  k.setRewindLED(false);
  k.setFastForwardLED(false);
  k.setStopLED(false);
  k.setPlayLED(false);
  k.setRecLED(false);
}

void turnOnLED(int index) {
  if      (index <  8) k.setSoloLED(index + 1, true);
  else if (index < 16) k.setMuteLED(index - 7, true);
  else if (index < 24) k.setRecordLED(index - 15, true);
  else if (index == 24) k.setCycleLED(true);
  else if (index == 25) k.setRewindLED(true);
  else if (index == 26) k.setFastForwardLED(true);
  else if (index == 27) k.setStopLED(true);
  else if (index == 28) k.setPlayLED(true);
  else if (index == 29) k.setRecLED(true);
}
