/**
 * LEDRawTest — standalone diagnostic sketch (no korgnano library)
 *
 * Tests LED control directly via javax.sound.midi, one step at a time.
 * Press keys to send individual commands:
 *
 *   1  — Send scene dump request (ask device for its current scene)
 *   2  — Send scene data back with LED mode = External (the "scene write" approach)
 *   3  — Send Scene Write Request (commits scene to device memory)
 *   4  — Send Native Mode In Req  (F0 42 40 00 01 13 00 00 01 F7)
 *   5  — Send CC: Solo 1 ON  (CC 32, value 127)
 *   6  — Send CC: Solo 1 OFF (CC 32, value 0)
 *   A  — Blink all 30 LEDs once (sends CC on/off for every LED)
 *   R  — Factory-reset approach: send all 6 Overtone sysex messages in sequence
 *
 * Watch the console for incoming MIDI messages from the device.
 * The device replies to scene dump requests and native mode requests, so
 * you can confirm it received the messages.
 */

import javax.sound.midi.*;

MidiDevice inDev, outDev;
Receiver outReceiver;
byte[] sceneData;  // filled in when device sends us a dump

void setup() {
  size(600, 340);
  textFont(createFont("Monospaced", 13));
  openDevice();
}

void draw() {
  background(20);
  fill(200);
  text("nanoKONTROL2 LED Raw Test", 20, 30);
  text("Device: " + (outDev != null ? "CONNECTED" : "NOT FOUND"), 20, 55);
  text("Scene data: " + (sceneData != null ? sceneData.length + " bytes" : "not received yet"), 20, 80);
  text("", 20, 100);
  text("1  Request scene dump from device", 20, 115);
  text("2  Send scene dump back with LED mode=External", 20, 135);
  text("3  Send Scene Write Request (commits to memory)", 20, 155);
  text("4  Send Native Mode In Request", 20, 175);
  text("5  CC 32 = 127 (Solo 1 ON)", 20, 195);
  text("6  CC 32 = 0   (Solo 1 OFF)", 20, 215);
  text("A  Blink all 30 LEDs", 20, 235);
  text("R  Full Overtone sequence (all 6 sysex messages)", 20, 255);
  text("E  Enable External LED mode (hardcoded blob, no round-trip)", 20, 275);
  text("T  Write scene: all buttons = Toggle", 20, 295);
  text("M  Write scene: all buttons = Momentary", 20, 315);
}

void keyPressed() {
  if (key == '1') requestSceneDump();
  else if (key == '2') sendSceneWithExternalLED();
  else if (key == '3') sendSceneWriteRequest();
  else if (key == '4') sendNativeModeIn();
  else if (key == '5') sendCC(32, 127);
  else if (key == '6') sendCC(32, 0);
  else if (key == 'a' || key == 'A') blinkAll();
  else if (key == 'r' || key == 'R') fullOvertoneSequence();
  else if (key == 'e' || key == 'E') enableExternalLEDHardcoded();
  else if (key == 't' || key == 'T') writeAllToggle();
  else if (key == 'm' || key == 'M') writeAllMomentary();
}

// ---- MIDI commands ----

void requestSceneDump() {
  println(">> Sending scene dump request...");
  sendSysex(new byte[] {
    (byte)0xf0, (byte)0x42, (byte)0x40,
    (byte)0x00, (byte)0x01, (byte)0x13, (byte)0x00,
    (byte)0x1f, (byte)0x10, (byte)0x00,
    (byte)0xf7
  });
}

void sendSceneWithExternalLED() {
  if (sceneData == null) {
    println("!! No scene data yet — press 1 first and wait for reply");
    return;
  }
  // Parameter 2 = LED mode. Apply the same encoding the library uses:
  // paramNumberToByteIndex(2) = 13 + 2 + (2/7) + 1 = 16
  sceneData[16] = 0x01;  // External LED mode
  println(">> Sending scene data with LED mode=External (byte[16]=0x01)...");
  sendSysex(sceneData);
}

void sendSceneWriteRequest() {
  println(">> Sending Scene Write Request...");
  sendSysex(new byte[] {
    (byte)0xf0, (byte)0x42, (byte)0x40,
    (byte)0x00, (byte)0x01, (byte)0x13, (byte)0x00,
    (byte)0x1f, (byte)0x11, (byte)0x00,
    (byte)0xf7
  });
}

void sendNativeModeIn() {
  println(">> Sending Native Mode In Request...");
  sendSysex(new byte[] {
    (byte)0xf0, (byte)0x42, (byte)0x40,
    (byte)0x00, (byte)0x01, (byte)0x13, (byte)0x00,
    (byte)0x00, (byte)0x00, (byte)0x01,
    (byte)0xf7
  });
}

// Enable External LED mode by building and sending a correctly 7-bit-encoded
// factory-default scene blob, then committing with a Scene Write Request.
//
// Spec (from Korg nanoKONTROL2 MIDI Implementation):
//   Full SysEx: F0 42 40 00 01 13 00  7F 7F 02  03 05  40  <388 bytes>  F7
//   - 339 raw parameter bytes encoded as 48 groups of 8 → 388 encoded bytes
//   - Encoding: for each group of 7 data bytes, prepend a "high bits" byte
//     containing the MSBs: [b6msb|b5msb|...|b0msb] then b0..b6 with bit7 cleared
//   - Since all nanoKONTROL2 params are 0x00..0x7F, all high-bits bytes = 0x00
//   - 48*7 = 336, last group = 3 bytes → 48+1=49 high-bits bytes, 339 data bytes = 388 total
//
// Scene.java's paramNumberToByteIndex(N) = 13 + N + floor(N/7) + 1
//   The +1 skips the 0x40 function byte at data[12]; +floor(N/7) skips high-bits bytes.
void enableExternalLEDHardcoded() {
  println(">> Building factory-default scene with External LED mode...");

  // 339 raw param bytes. All zeros = factory default except LED mode.
  // Layout per spec TABLE 1:
  //   param 0: global MIDI ch
  //   param 1: control mode (0=CC)
  //   param 2: LED mode (0=Internal, 1=External)  ← set this to 1
  //   params 3..250: 8 groups × 31 params
  //     each group: [0]=grp-midi-ch, [1..5]=slider, [6..11]=knob,
  //                 [12..17]=solo, [18..23]=mute, [24..29]=rec, [30]=reserved
  //   param 251: transport MIDI ch
  //   params 252..317: 11 transport buttons × 6 params
  //     each button: [0]=assignType, [1]=behavior, [2]=cc, [3]=offVal, [4]=onVal, [5]=reserved
  //   params 318..338: 21 reserved bytes
  int NUM_PARAMS = 339;
  byte[] p = new byte[NUM_PARAMS];

  p[2] = 0x01; // LED mode = External

  // Groups: factory defaults have each control assigned with standard CC numbers
  int[] sliderCC = {0,1,2,3,4,5,6,7};
  int[] knobCC   = {16,17,18,19,20,21,22,23};
  int[] soloCC   = {32,33,34,35,36,37,38,39};
  int[] muteCC   = {48,49,50,51,52,53,54,55};
  int[] recCC    = {64,65,66,67,68,69,70,71};

  for (int g = 0; g < 8; g++) {
    int b = 3 + g * 31;
    // slider: assignType=1, cc, min=0, max=127
    p[b+1]=1; p[b+2]=0; p[b+3]=(byte)sliderCC[g]; p[b+4]=0; p[b+5]=127;
    // knob: assignType=1, cc, min=0, max=127
    p[b+7]=1; p[b+8]=0; p[b+9]=(byte)knobCC[g]; p[b+10]=0; p[b+11]=127;
    // solo: assignType=1, behavior=0(momentary), cc, off=0, on=127
    p[b+13]=1; p[b+14]=0; p[b+15]=(byte)soloCC[g]; p[b+16]=0; p[b+17]=127;
    // mute
    p[b+19]=1; p[b+20]=0; p[b+21]=(byte)muteCC[g]; p[b+22]=0; p[b+23]=127;
    // rec
    p[b+25]=1; p[b+26]=0; p[b+27]=(byte)recCC[g]; p[b+28]=0; p[b+29]=127;
  }

  // Transport buttons (order per Scene.java constructor):
  // prevTrack=0x3A, nextTrack=0x3B, cycle=0x2E, setMarker=0x3C, prevMarker=0x3D,
  // nextMarker=0x3E, rewind=0x2B, ff=0x2C, stop=0x2A, play=0x29, rec=0x2D
  int[] transportCC = {0x3A,0x3B,0x2E,0x3C,0x3D,0x3E,0x2B,0x2C,0x2A,0x29,0x2D};
  for (int t = 0; t < 11; t++) {
    int b = 252 + t * 6;
    p[b]=1; p[b+1]=0; p[b+2]=(byte)transportCC[t]; p[b+3]=0; p[b+4]=127;
  }

  // 7-bit encode: emit 7 data bytes then 1 high-bits byte (MSBs of the 7 bytes).
  // The high-bits byte comes AFTER the 7 data bytes (confirmed by paramNumberToByteIndex
  // which has the gap byte after every 7th param, not before).
  // Since all params <= 0x7F, all high-bits bytes = 0x00.
  // 339 params → 48 full groups + 3 remainder = 49 high-bits bytes + 339 data = 388 bytes.
  byte[] encoded = new byte[388];
  int ei = 0;
  for (int i = 0; i < NUM_PARAMS; i++) {
    encoded[ei++] = (byte)(p[i] & 0x7f);
    if (i % 7 == 6) encoded[ei++] = 0x00; // high bits byte after every 7th
  }
  // final group (3 remaining params) needs its high-bits byte too
  if (NUM_PARAMS % 7 != 0) encoded[ei++] = 0x00;
  println(">> Encoded " + ei + " bytes (expected 388)");

  // Assemble full SysEx:
  //   F0 42 40 00 01 13 00  7F 7F 02  03 05  40  <388 bytes>  F7
  // Total = 7 + 3 + 2 + 1 + 388 + 1 = 402 bytes
  byte[] msg = new byte[402];
  int mi = 0;
  msg[mi++]=(byte)0xf0; msg[mi++]=(byte)0x42; msg[mi++]=(byte)0x40;
  msg[mi++]=(byte)0x00; msg[mi++]=(byte)0x01; msg[mi++]=(byte)0x13; msg[mi++]=(byte)0x00;
  msg[mi++]=(byte)0x7f; msg[mi++]=(byte)0x7f; msg[mi++]=(byte)0x02;
  msg[mi++]=(byte)0x03; msg[mi++]=(byte)0x05;
  msg[mi++]=(byte)0x40; // function ID = Current Scene Data Dump (data[12] in Scene.java)
  for (int i = 0; i < ei; i++) msg[mi++] = encoded[i];
  msg[mi++]=(byte)0xf7;
  println(">> Message length: " + mi + " bytes (expected 402)");
  // Verify key bytes before sending:
  //   msg[12] = 0x40 (function ID, checked by Scene.java)
  //   msg[16] = LED mode param (paramNumberToByteIndex(2) = 13+2+0+1 = 16)
  //             should be 0x01 for External
  println(">> msg[12]=" + hex(msg[12]) + " (expect 40)  msg[16]=" + hex(msg[16]) + " (expect 01)");
  // Also print msg[13..20] so we can see the first 7 params + high-bits byte
  print(">> msg[13..21]: ");
  for (int i = 13; i <= 21; i++) print(hex(msg[i]) + " ");
  println();

  sendSysex(msg);
  delay(200);
  sendSceneWriteRequest();
  println(">> Done. Now try pressing 5 to turn on Solo 1 LED.");
}

// Write scene with all buttons in Toggle (1) or Momentary (0) mode.
// Button behavior is param offset +1 within each button block (solo/mute/rec/transport).
// paramNumberToByteIndex(N) = 13 + N + floor(N/7) + 1 — but here we just build the full blob.
void writeAllToggle()     { writeAllButtonMode(1); }
void writeAllMomentary()  { writeAllButtonMode(0); }

void writeAllButtonMode(int mode) {
  String label = (mode == 1) ? "Toggle" : "Momentary";
  println(">> Writing scene: all buttons = " + label);

  int NUM_PARAMS = 339;
  byte[] p = new byte[NUM_PARAMS];
  // Keep LED mode = Internal (0), standard CC assignments
  int[] sliderCC = {0,1,2,3,4,5,6,7};
  int[] knobCC   = {16,17,18,19,20,21,22,23};
  int[] soloCC   = {32,33,34,35,36,37,38,39};
  int[] muteCC   = {48,49,50,51,52,53,54,55};
  int[] recCC    = {64,65,66,67,68,69,70,71};

  for (int g = 0; g < 8; g++) {
    int b = 3 + g * 31;
    p[b+1]=1; p[b+3]=(byte)sliderCC[g]; p[b+5]=127;
    p[b+7]=1; p[b+9]=(byte)knobCC[g];   p[b+11]=127;
    // solo: behavior at +14
    p[b+13]=1; p[b+14]=(byte)mode; p[b+15]=(byte)soloCC[g]; p[b+16]=0; p[b+17]=127;
    // mute: behavior at +20
    p[b+19]=1; p[b+20]=(byte)mode; p[b+21]=(byte)muteCC[g]; p[b+22]=0; p[b+23]=127;
    // rec: behavior at +26
    p[b+25]=1; p[b+26]=(byte)mode; p[b+27]=(byte)recCC[g];  p[b+28]=0; p[b+29]=127;
  }

  // Transport buttons: behavior at offset +1 within each 6-param block
  int[] transportCC = {0x3A,0x3B,0x2E,0x3C,0x3D,0x3E,0x2B,0x2C,0x2A,0x29,0x2D};
  for (int t = 0; t < 11; t++) {
    int b = 252 + t * 6;
    p[b]=1; p[b+1]=(byte)mode; p[b+2]=(byte)transportCC[t]; p[b+3]=0; p[b+4]=127;
  }

  // Encode and send (same as enableExternalLEDHardcoded)
  byte[] encoded = new byte[388];
  int ei = 0;
  for (int i = 0; i < NUM_PARAMS; i++) {
    encoded[ei++] = (byte)(p[i] & 0x7f);
    if (i % 7 == 6) encoded[ei++] = 0x00;
  }
  if (NUM_PARAMS % 7 != 0) encoded[ei++] = 0x00;

  byte[] msg = new byte[402];
  int mi = 0;
  msg[mi++]=(byte)0xf0; msg[mi++]=(byte)0x42; msg[mi++]=(byte)0x40;
  msg[mi++]=(byte)0x00; msg[mi++]=(byte)0x01; msg[mi++]=(byte)0x13; msg[mi++]=(byte)0x00;
  msg[mi++]=(byte)0x7f; msg[mi++]=(byte)0x7f; msg[mi++]=(byte)0x02;
  msg[mi++]=(byte)0x03; msg[mi++]=(byte)0x05; msg[mi++]=(byte)0x40;
  for (int i = 0; i < ei; i++) msg[mi++] = encoded[i];
  msg[mi++]=(byte)0xf7;

  sendSysex(msg);
  delay(200);
  sendSceneWriteRequest();
  println(">> Done. Press a Solo/Mute/Rec button — it should latch in " + label + " mode.");
}

void sendCC(int cc, int value) {
  println(">> CC " + cc + " = " + value);
  try {
    ShortMessage m = new ShortMessage();
    m.setMessage(ShortMessage.CONTROL_CHANGE, 0, cc, value);
    outReceiver.send(m, -1);
  } catch (Exception e) { println(e); }
}

void blinkAll() {
  println(">> Blinking all 30 LEDs ON...");
  int[] ccs = {32,33,34,35,36,37,38,39, 48,49,50,51,52,53,54,55, 64,65,66,67,68,69,70,71, 46,43,44,42,41,45};
  for (int cc : ccs) sendCC(cc, 127);
  delay(500);
  println(">> Turning all 30 LEDs OFF...");
  for (int cc : ccs) sendCC(cc, 0);
}

// The exact sequence recorded from Korg Kontrol Editor by the Overtone project
void fullOvertoneSequence() {
  println(">> Sending full Overtone sequence...");

  // sysex-1,3,5: Universal Identity Request
  byte[] identityReq = {(byte)0xf0, 0x7e, 0x7f, 0x06, 0x01, (byte)0xf7};

  // sysex-2: Mode Request
  byte[] modeReq = {
    (byte)0xf0, (byte)0x42, (byte)0x40, (byte)0x00, (byte)0x01, (byte)0x13, (byte)0x00,
    (byte)0x1f, (byte)0x12, (byte)0x00,
    (byte)0xf7
  };

  // sysex-6: Scene Write Request
  byte[] sceneWriteReq = {
    (byte)0xf0, (byte)0x42, (byte)0x40, (byte)0x00, (byte)0x01, (byte)0x13, (byte)0x00,
    (byte)0x1f, (byte)0x11, (byte)0x00,
    (byte)0xf7
  };

  sendSysex(identityReq);
  delay(50);
  sendSysex(modeReq);
  delay(50);

  if (sceneData == null) {
    println("!! No scene data for sysex-4. Press 1 first to get scene dump, then R again.");
    return;
  }

  sendSysex(identityReq);
  delay(50);
  sceneData[16] = 0x01; // External LED mode
  sendSysex(sceneData);
  delay(50);
  sendSysex(identityReq);
  delay(50);
  sendSysex(sceneWriteReq);
  println(">> Sequence complete. Try pressing 5 to turn on Solo 1 LED.");
}

// ---- low-level helpers ----

void openMidiDevice(MidiDevice dev) {
  MidiOpener.openDevice(dev);
}

void sendSysex(byte[] data) {
  try {
    SysexMessage m = new SysexMessage(data, data.length);
    outReceiver.send(m, -1);
  } catch (Exception e) { println(e); }
}

// ---- device setup & incoming MIDI ----

void openDevice() {
  println("All MIDI devices:");
  for (MidiDevice.Info info : MidiSystem.getMidiDeviceInfo()) {
    boolean isNano = info.getName().contains("nanoKONTROL2") ||
                     info.getDescription().contains("nanoKONTROL2");
    try {
      MidiDevice dev = MidiSystem.getMidiDevice(info);
      println("  [" + (isNano ? "NANO" : "    ") + "] " + info.getName()
        + " | rx=" + dev.getMaxReceivers()
        + " tx=" + dev.getMaxTransmitters()
        + " | " + info.getDescription());
    } catch (Exception e) {}
  }

  // Pass 1: find a single device that can do both input AND output (macOS CoreMIDI often has this)
  for (MidiDevice.Info info : MidiSystem.getMidiDeviceInfo()) {
    boolean isNano = info.getName().contains("nanoKONTROL2") ||
                     info.getDescription().contains("nanoKONTROL2");
    if (!isNano) continue;
    try {
      MidiDevice dev = MidiSystem.getMidiDevice(info);
      if (dev.getMaxReceivers() != 0 && dev.getMaxTransmitters() != 0) {
        MidiOpener.openDevice(dev);
        outDev = dev;
        inDev = dev;
        outReceiver = dev.getReceiver();
        dev.getTransmitter().setReceiver(new MidiReceiver());
        println("Bidirectional: " + info.getName());
        return;
      }
    } catch (Exception e) { println(e); }
  }

  // Pass 2: find separate in/out devices, prefer same name prefix
  String preferredName = null;
  for (MidiDevice.Info info : MidiSystem.getMidiDeviceInfo()) {
    boolean isNano = info.getName().contains("nanoKONTROL2") ||
                     info.getDescription().contains("nanoKONTROL2");
    if (!isNano) continue;
    try {
      MidiDevice dev = MidiSystem.getMidiDevice(info);
      MidiOpener.openDevice(dev);
      if (outDev == null && dev.getMaxReceivers() != 0) {
        outDev = dev;
        outReceiver = dev.getReceiver();
        preferredName = info.getName();
        println("Output: " + info.getName());
      }
      if (inDev == null && dev.getMaxTransmitters() != 0) {
        inDev = dev;
        dev.getTransmitter().setReceiver(new MidiReceiver());
        println("Input:  " + info.getName());
      }
    } catch (Exception e) { println(e); }
  }
  if (outDev == null) println("!! nanoKONTROL2 not found");
}

class MidiReceiver implements Receiver {
  public void send(MidiMessage msg, long ts) {
    byte[] d = msg.getMessage();
    if (msg.getStatus() == SysexMessage.SYSTEM_EXCLUSIVE) {
      println("<< SysEx (" + d.length + " bytes): " + hex(d));
      // If it looks like a scene dump (data[7]==0x7f, data[12]==0x40), store it
      if (d.length > 12 && (d[7] & 0xff) == 0x7f && (d[12] & 0xff) == 0x40) {
        sceneData = d;
        println("   ^ Stored as scene data. LED mode byte[16]=" + hex(d[16]));
      }
    } else {
      println("<< MIDI status=" + hex((byte)msg.getStatus()) +
              " d1=" + hex(d.length > 1 ? d[1] : 0) +
              " d2=" + hex(d.length > 2 ? d[2] : 0));
    }
  }
  public void close() {}

  String hex(byte[] b) {
    StringBuilder sb = new StringBuilder();
    for (byte x : b) sb.append(String.format("%02X ", x));
    return sb.toString().trim();
  }
  String hex(byte b) { return String.format("%02X", b); }
}
