# Plan: LED Control + Toggle LED Fix

## Context

The korgnano library reads input from a Korg nanoKONTROL2 via MIDI, and can configure button Toggle/Momentary behavior via SysEx scene dumps. However, it has no way to control the button LEDs from code.

Two related features are requested:
1. **Manual LED control** — explicitly turn individual button LEDs on/off
2. **Auto-sync LED mode** — LEDs automatically mirror the boolean state returned by the library
3. **Toggle LED fix** — when buttons are in Toggle mode, LEDs should stay lit when toggled on (naturally solved by #2: auto-sync picks up the toggled state from the device's CC messages)

The nanoKONTROL2 supports "External LED" mode where the host controls LEDs via MIDI CC messages on the same CC channels it sends input on (solo=32-39, mute=48-55, rec=64-71, transport=41-46). Value 127=on, 0=off.

## Files to Modify

- `src/main/java/korgnano/Scene.java` — add `setLedMode()`
- `src/main/java/korgnano/Kontrol2.java` — all LED logic
- `examples/kontrol2/LEDDemo/LEDDemo.pde` — new example (create)

## Implementation Steps

### 1. Scene.java — add `setLedMode()`

Add one package-private method that returns a `SceneChange` for scene param 2 (LED mode byte: 0=Internal, 1=External). Pattern mirrors the existing `setBehavior()` methods:

```java
SceneChange setLedMode(boolean external) {
    byte newVal = (byte)(external ? 0x01 : 0x00);
    return writeToScene(2, newVal);
}
```

### 2. Kontrol2.java — new fields

```java
private volatile boolean autoLED = false;
private volatile boolean externalLEDMode = false;

// CC numbers for LED control (same as input CC channels per nanoKONTROL2 spec)
private static final int CC_SOLO_BASE   = 32;
private static final int CC_MUTE_BASE   = 48;
private static final int CC_RECORD_BASE = 64;
private static final int CC_CYCLE       = 46;
private static final int CC_REWIND      = 43;
private static final int CC_FF          = 44;
private static final int CC_STOP        = 42;
private static final int CC_PLAY        = 41;
private static final int CC_REC         = 45;
```

### 3. Kontrol2.java — `setLED()` private helper

Sends a MIDI CC ShortMessage directly to `outDevice`:

```java
private void setLED(int cc, boolean on) {
    try {
        ShortMessage message = new ShortMessage();
        message.setMessage(ShortMessage.CONTROL_CHANGE, 0, cc, on ? 127 : 0);
        outDevice.getReceiver().send(message, 0);
    } catch (InvalidMidiDataException x) {
        System.out.println(x);
    } catch (MidiUnavailableException x) {
        System.out.println(x);
    }
}
```

### 4. Kontrol2.java — `enableExternalLEDMode()` private helper

```java
private void enableExternalLEDMode() {
    if (!externalLEDMode) {
        externalLEDMode = true;
        queueSceneChange(scene.setLedMode(true));
    }
}
```

If `scene.data` is null at call time, `queueSceneChange` holds the change until the scene dump arrives — same behavior as `buttonMode()` calls in `setup()`.

### 5. Kontrol2.java — public LED setters

```java
public void setSoloLED(int index, boolean on)   { setLED(CC_SOLO_BASE + (index-1), on); }
public void setMuteLED(int index, boolean on)   { setLED(CC_MUTE_BASE + (index-1), on); }
public void setRecordLED(int index, boolean on) { setLED(CC_RECORD_BASE + (index-1), on); }
public void setCycleLED(boolean on)             { setLED(CC_CYCLE, on); }
public void setRewindLED(boolean on)            { setLED(CC_REWIND, on); }
public void setFastForwardLED(boolean on)       { setLED(CC_FF, on); }
public void setStopLED(boolean on)              { setLED(CC_STOP, on); }
public void setPlayLED(boolean on)              { setLED(CC_PLAY, on); }
public void setRecLED(boolean on)               { setLED(CC_REC, on); }
```

Index is 1-based, matching the rest of the API. The caller is responsible for enabling External LED mode first (via `autoLED(true)`) — otherwise the device ignores CC messages in Internal mode.

### 6. Kontrol2.java — `autoLED()` public method

```java
public void autoLED(boolean enabled) {
    this.autoLED = enabled;
    if (enabled) {
        enableExternalLEDMode();
    }
}
```

### 7. Kontrol2.java — modify `send()` to auto-sync LEDs

After each button state update in the existing if/else chain, add an `autoLED` guard:

```java
else if (32 <= channelId && channelId <= 39) {
    int idx = channelId - 32;
    soloButtons[idx] = messageValue == 127;
    if (autoLED) setSoloLED(idx + 1, soloButtons[idx]);
}
else if (48 <= channelId && channelId <= 55) {
    int idx = channelId - 48;
    muteButtons[idx] = messageValue == 127;
    if (autoLED) setMuteLED(idx + 1, muteButtons[idx]);
}
else if (64 <= channelId && channelId <= 71) {
    int idx = channelId - 64;
    recordButtons[idx] = messageValue == 127;
    if (autoLED) setRecordLED(idx + 1, recordButtons[idx]);
}
else if (channelId == 46) { cycle = messageValue == 127;       if (autoLED) setCycleLED(cycle); }
else if (channelId == 43) { rewind = messageValue == 127;      if (autoLED) setRewindLED(rewind); }
else if (channelId == 44) { fastForward = messageValue == 127; if (autoLED) setFastForwardLED(fastForward); }
else if (channelId == 42) { stop = messageValue == 127;        if (autoLED) setStopLED(stop); }
else if (channelId == 41) { play = messageValue == 127;        if (autoLED) setPlayLED(play); }
else if (channelId == 45) { recordBtn = messageValue == 127;   if (autoLED) setRecLED(recordBtn); }
```

Toggle LED fix: in Toggle mode the device sends 127 on first press (LED on) and 0 on second press (LED off). Auto-sync catches both — no special casing needed.

prevTrack/nextTrack/setMarker/prevMarker/nextMarker have no hardware LEDs, so they're excluded.

## New Example: LEDDemo

Create `examples/kontrol2/LEDDemo/LEDDemo.pde` — cycles through every LED one at a time, demonstrating manual LED control:

```java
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
```

## Verification

1. Build the library (`./gradlew build` or from Processing)
2. Run `LEDDemo.pde` — verify each LED lights up in sequence across the physical controller
3. Run `FullSimulator.pde` — add `k.autoLED(true)` in `setup()` and verify:
   - Solo/Mute/Rec button LEDs mirror the on-screen visual state
   - Transport button LEDs work correctly in both Momentary and Toggle modes
4. Optionally test manual setters: call `k.autoLED(true)` then `k.autoLED(false)` to disable auto-sync while keeping External mode active, then drive LEDs manually with `setSoloLED(1, true)` etc.
