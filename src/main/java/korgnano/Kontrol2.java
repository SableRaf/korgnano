package korgnano;

import javax.sound.midi.*;
import java.util.Queue;
import java.util.LinkedList;

public class Kontrol2 implements Receiver {
  private MidiDevice inDevice;
  private MidiDevice outDevice;
  private Scene scene;
  private Queue<SceneChange> sceneChanges;
  private boolean debug;

  public Kontrol2() {
    this(false);
  }
  public Kontrol2(boolean debug) {
    this.debug = debug;

    debug("----------------------------------");
    debug(" Hi!");
    debug(" Since you're debugging, you might want to know how to factory-reset your Korg nanoKontrol2:");
    debug(" 1. Unplug it from USB");
    debug(" 2. Hold down these buttons: Previous Track, Next Track, Cycle");
    debug(" 3. Plug in the USB");
    debug(" Once the 'Rewind', 'Fast Forward', 'Stop', 'Play', and 'Record' buttons stop blinking, let go.");
    debug(" You're all set.");
    debug("----------------------------------");

    this.inDevice = getNanoKontrol2InputDevice();
    this.outDevice = getNanoKontrol2OutputDevice();
    this.scene = new Scene();
    this.sceneChanges = new LinkedList<SceneChange>();
    requestSceneData();
  }

  private void requestSceneData() {
    debug("Requesting scene data...");
    sendMessageToDevice(new byte[] {
      (byte)0xf0, // exclusive status
        (byte)0x42, // ...for Korg
        (byte)0x40, // 4g, where g = the Global midi channel. I'm assuming it's 0 here, but that could change.
        (byte)0x00, // "Software Project (nanoKONTROL2: 000113H)". IDK
        (byte)0x01, // no info
        (byte)0x13, // no info
        (byte)0x00, // "Sub ID",
        (byte)0x1f, // 00 = Native mode I/O Request, 1f = Data dump request, 7f = data dump
        (byte)0x10, // 10 = current scene data dump request (if prev byte == 1f)
        (byte)0x00, // sort of an empty placeholder for the data
        (byte)0xf7  // EOX ("End of Exclusive")
    });
    // On macOS, javax.sound.midi cannot receive SysEx replies from the nanoKONTROL2
    // (the CTRL port is output-only). Start a timer: if no scene data arrives within
    // 500ms, synthesize a factory-default scene so queued changes can be applied.
    new SceneFallback(500).start();
  }

  class SceneFallback extends Thread {
    private final int msTimeout;
    SceneFallback(int ms) { this.msTimeout = ms; }
    public void run() {
      try { sleep(msTimeout); } catch (InterruptedException x) {}
      if (scene.data != null) return; // reply arrived in time
      debug("No scene dump received within " + msTimeout + "ms — using factory-default scene (macOS workaround)");
      scene.setData(buildFactoryDefaultScene());
      scheduleScenePump();
    }
  }

  // Builds a 402-byte scene data message matching the factory defaults of the
  // nanoKONTROL2 (all controls assigned, LED mode = Internal by default).
  // Format: F0 42 40 00 01 13 00  7F 7F 02  03 05  40  <388 encoded bytes>  F7
  // Encoding: 339 raw params, 7 data bytes followed by 1 high-bits byte each group.
  // Since all param values are <= 0x7F, all high-bits bytes are 0x00.
  private byte[] buildFactoryDefaultScene() {
    final int NUM_PARAMS = 339;
    byte[] p = new byte[NUM_PARAMS];
    // param 0=global MIDI ch, 1=control mode (0=CC), 2=LED mode (0=Internal)
    int[] sliderCC = {0,1,2,3,4,5,6,7};
    int[] knobCC   = {16,17,18,19,20,21,22,23};
    int[] soloCC   = {32,33,34,35,36,37,38,39};
    int[] muteCC   = {48,49,50,51,52,53,54,55};
    int[] recCC    = {64,65,66,67,68,69,70,71};
    for (int g = 0; g < 8; g++) {
      int b = 3 + g * 31;
      p[b+1]=1; p[b+3]=(byte)sliderCC[g]; p[b+5]=127;
      p[b+7]=1; p[b+9]=(byte)knobCC[g];   p[b+11]=127;
      p[b+13]=1; p[b+15]=(byte)soloCC[g]; p[b+17]=127;
      p[b+19]=1; p[b+21]=(byte)muteCC[g]; p[b+23]=127;
      p[b+25]=1; p[b+27]=(byte)recCC[g];  p[b+29]=127;
    }
    int[] transportCC = {0x3A,0x3B,0x2E,0x3C,0x3D,0x3E,0x2B,0x2C,0x2A,0x29,0x2D};
    for (int t = 0; t < 11; t++) {
      int b = 252 + t * 6;
      p[b]=1; p[b+2]=(byte)transportCC[t]; p[b+4]=127;
    }
    // 7-bit encode: 7 data bytes then 1 high-bits byte
    byte[] encoded = new byte[388];
    int ei = 0;
    for (int i = 0; i < NUM_PARAMS; i++) {
      encoded[ei++] = (byte)(p[i] & 0x7f);
      if (i % 7 == 6) encoded[ei++] = 0x00;
    }
    if (NUM_PARAMS % 7 != 0) encoded[ei++] = 0x00;
    // assemble full message
    byte[] msg = new byte[402];
    int mi = 0;
    msg[mi++]=(byte)0xf0; msg[mi++]=(byte)0x42; msg[mi++]=(byte)0x40;
    msg[mi++]=(byte)0x00; msg[mi++]=(byte)0x01; msg[mi++]=(byte)0x13; msg[mi++]=(byte)0x00;
    msg[mi++]=(byte)0x7f; msg[mi++]=(byte)0x7f; msg[mi++]=(byte)0x02;
    msg[mi++]=(byte)0x03; msg[mi++]=(byte)0x05; msg[mi++]=(byte)0x40;
    for (int i = 0; i < ei; i++) msg[mi++] = encoded[i];
    msg[mi++]=(byte)0xf7;
    return msg;
  }

  private void sendMessageToDevice(byte[] messageBytes) {
    debug("Sending message: ...");
    try {
      SysexMessage message = new SysexMessage(messageBytes, messageBytes.length);

      // Always send 0 for the current timestamp. According to themidibus' README,
      // passing the timestamps breaks MMJ, and passing 0 doesn't seem to affect
      // it on Linux, so, just do that. If we find a reason to send actual
      // timestamps, we'll reconsider.
      outDevice.getReceiver().send(message, 0);
      // outDevice.getReceiver().send(message, System.currentTimeMillis());

    } catch(InvalidMidiDataException x) {  // if you borked the message
      System.out.println(x);
    } catch(MidiUnavailableException x) { // sheesh
      System.out.println(x);
    }
  }

  private volatile boolean autoLED = false;
  private volatile boolean externalLEDMode = false;
  private volatile boolean pendingExternalLED = false;  // true once scene write for LED mode is queued

  private static final int CC_SOLO_BASE   = 32;
  private static final int CC_MUTE_BASE   = 48;
  private static final int CC_RECORD_BASE = 64;
  private static final int CC_CYCLE       = 46;
  private static final int CC_REWIND      = 43;
  private static final int CC_FF          = 44;
  private static final int CC_STOP        = 42;
  private static final int CC_PLAY        = 41;
  private static final int CC_REC         = 45;

  private int[] sliders = new int[8];
  private int[] dials = new int[8];
  private boolean[] soloButtons = new boolean[8];
  private boolean[] muteButtons = new boolean[8];
  private boolean[] recordButtons = new boolean[8];
  private boolean prevTrack;
  private boolean nextTrack;
  private boolean setMarker;
  private boolean prevMarker;
  private boolean nextMarker;
  private boolean cycle;
  private boolean rewind;
  private boolean fastForward;
  private boolean stop;
  private boolean play;
  private boolean rec;

  public int slider(int index) {
    return sliders[index-1];
  }
  public int dial(int index) {
    return dials[index-1];
  }
  public boolean solo(int index) {
    return soloButtons[index-1];
  }
  public boolean mute(int index) {
    return muteButtons[index-1];
  }
  public boolean rec(int index) {
    return recordButtons[index-1];
  }
  public boolean prevTrack() { return this.prevTrack; }
  public boolean nextTrack() { return this.nextTrack; }
  public boolean setMarker() { return this.setMarker; }
  public boolean prevMarker() { return this.prevMarker; }
  public boolean nextMarker() { return this.nextMarker; }
  public boolean cycle() { return this.cycle; }
  public boolean rewind() { return this.rewind; }
  public boolean fastForward() { return this.fastForward; }
  public boolean stop() { return this.stop; }
  public boolean play() { return this.play; }
  public boolean rec() { return this.rec; }

  private void setLED(int cc, boolean on) {
    if (!externalLEDMode) return;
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

  private static final byte[] SCENE_WRITE_REQUEST = {
    (byte)0xf0, (byte)0x42, (byte)0x40,
    (byte)0x00, (byte)0x01, (byte)0x13,
    (byte)0x00, (byte)0x1f, (byte)0x11, (byte)0x00,
    (byte)0xf7
  };

  private void enableExternalLEDMode() {
    if (!pendingExternalLED) {
      pendingExternalLED = true;
      queueSceneChange(scene.setLedMode(true));
    }
  }

  public void autoLED(boolean enabled) {
    this.autoLED = enabled;
    if (enabled) {
      enableExternalLEDMode();
    }
  }

  public void setSoloLED(int index, boolean on)   { setLED(CC_SOLO_BASE   + (index-1), on); }
  public void setMuteLED(int index, boolean on)   { setLED(CC_MUTE_BASE   + (index-1), on); }
  public void setRecordLED(int index, boolean on) { setLED(CC_RECORD_BASE + (index-1), on); }
  public void setCycleLED(boolean on)             { setLED(CC_CYCLE, on); }
  public void setRewindLED(boolean on)            { setLED(CC_REWIND, on); }
  public void setFastForwardLED(boolean on)       { setLED(CC_FF, on); }
  public void setStopLED(boolean on)              { setLED(CC_STOP, on); }
  public void setPlayLED(boolean on)              { setLED(CC_PLAY, on); }
  public void setRecLED(boolean on)               { setLED(CC_REC, on); }

  public void buttonMode(ButtonMode buttonMode) {
    soloMode(buttonMode);
    muteMode(buttonMode);
    recordMode(buttonMode);
    transportButtonsMode(buttonMode);
  }
  public void buttonMode(int index, ButtonMode buttonMode) {
    soloMode(index, buttonMode);
    muteMode(index, buttonMode);
    recordMode(index, buttonMode);
  }
  public void soloMode(ButtonMode buttonMode) {
    for (int i = 1; i <= 8; i++) {
      soloMode(i, buttonMode);
    }
  }
  public void muteMode(ButtonMode buttonMode) {
    for (int i = 1; i <= 8; i++) {
      muteMode(i, buttonMode);
    }
  }
  public void recordMode(ButtonMode buttonMode) {
    for (int i = 1; i <= 8; i++) {
      recordMode(i, buttonMode);
    }
  }
  public void soloMode(int index, ButtonMode buttonMode) {
    queueSceneChange(scene.group(index).soloButton().setBehavior(buttonMode));
  }
  public void muteMode(int index, ButtonMode buttonMode) {
    queueSceneChange(scene.group(index).muteButton().setBehavior(buttonMode));
  }
  public void recordMode(int index, ButtonMode buttonMode) {
    queueSceneChange(scene.group(index).recordButton().setBehavior(buttonMode));
  }
  public void transportButtonsMode(ButtonMode md) {
    cycleButtonMode(md);
    rewindButtonMode(md);
    fastForwardButtonMode(md);
    stopButtonMode(md);
    playButtonMode(md);
    recMode(md);
  }
  public void cycleButtonMode(ButtonMode md) { queueSceneChange(scene.cycle().setBehavior(md)); }
  public void rewindButtonMode(ButtonMode md) { queueSceneChange(scene.rewind().setBehavior(md)); }
  public void fastForwardButtonMode(ButtonMode md) { queueSceneChange(scene.fastForward().setBehavior(md)); }
  public void stopButtonMode(ButtonMode md) { queueSceneChange(scene.stop().setBehavior(md)); }
  public void playButtonMode(ButtonMode md) { queueSceneChange(scene.play().setBehavior(md)); }
  public void recMode(ButtonMode md) { queueSceneChange(scene.rec().setBehavior(md)); }




  // queuing scene writes
  void queueSceneChange(SceneChange sc) {
    debug("Queueing SceneChange. (" + sceneChanges.size() + " change queued.) " + (scene.data == null ? "(No scene data)" : ""));
    sceneChanges.add(sc);
    if (scene.data != null && sceneChanges.size() == 1) {
      scheduleScenePump();
    }
  }

  void scheduleScenePump() {
    debug("Scheduling Scene Pump in 25ms");
    new ScenePumper(25).start();
  }

  class ScenePumper extends Thread {
    private final int msDelay;
    ScenePumper(int msDelay) {
      this.msDelay = msDelay;
    }
    public void run() {
      try {
        sleep(msDelay);
      } catch (InterruptedException x) {}
      pumpSceneChanges();
    }

    private void pumpSceneChanges() {
      // Get the current size first, in case new messages come in in the meantime.
      while(!sceneChanges.isEmpty()) {
        SceneChange sc = sceneChanges.remove();
        debug("Applying SceneChange...");
        scene.data[sc.byteArrayIndex] = sc.newValue;
      }
      debug("Sending SceneChange request.");
      sendMessageToDevice(scene.data);
      sendMessageToDevice(SCENE_WRITE_REQUEST);
      if (pendingExternalLED) externalLEDMode = true;
    }
  }




  // Receiver methods:
  public void send(MidiMessage midiMessage, long timestamp) {  // send, aka receive
    debug("WE GOT ONE! " + midiMessage.getStatus() + " " + ShortMessage.CONTROL_CHANGE);
    if (midiMessage.getStatus() == ShortMessage.CONTROL_CHANGE) {  // nanoKONTROL only sends CONTROL messages. (Well. Sysex messages, too.)
      ShortMessage message = (ShortMessage)midiMessage;

      int channelId = message.getData1();
      int messageValue = message.getData2();

      debug(channelId + ": " + messageValue);

      if (0 <= channelId && channelId <= 7) {
        sliders[channelId] = messageValue;
      }
      else if (16 <= channelId && channelId <= 24) {
        dials[channelId-16] = messageValue;
      }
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
      else if (channelId == 58) { prevTrack = messageValue == 127; }
      else if (channelId == 59) { nextTrack = messageValue == 127; }
      else if (channelId == 60) { setMarker = messageValue == 127; }
      else if (channelId == 61) { prevMarker = messageValue == 127; }
      else if (channelId == 62) { nextMarker = messageValue == 127; }
      else if (channelId == 46) { cycle = messageValue == 127;       if (autoLED) setCycleLED(cycle); }
      else if (channelId == 43) { rewind = messageValue == 127;      if (autoLED) setRewindLED(rewind); }
      else if (channelId == 44) { fastForward = messageValue == 127; if (autoLED) setFastForwardLED(fastForward); }
      else if (channelId == 42) { stop = messageValue == 127;        if (autoLED) setStopLED(stop); }
      else if (channelId == 41) { play = messageValue == 127;        if (autoLED) setPlayLED(play); }
      else if (channelId == 45) { rec = messageValue == 127;         if (autoLED) setRecLED(rec); }
    }
    else {
      byte[] data = midiMessage.getMessage();
      debug("Got a message..." + data.length + " bytes long");

      if (midiMessage.getStatus() == SysexMessage.SYSTEM_EXCLUSIVE) {
        debug("Got a scene dump!");
        if (data[7] == 0x7f && data[12] == 0x40) {
          scene.setData(data);
          scheduleScenePump();
          // if (debug) { scene.display(); }
        }
      }
    }
  }

  protected void finalize() throws Throwable {
    close();
    super.finalize();
  }

  public void close() {
    this.inDevice.close();
    this.outDevice.close();
  }

  // initialization methods
  private MidiDevice getNanoKontrol2InputDevice() {
    return getNanoKontrol2Device(true);
  }
  private MidiDevice getNanoKontrol2OutputDevice() {
    return getNanoKontrol2Device(false);
  }
  private MidiDevice getNanoKontrol2Device(boolean forInput) {
    for (MidiDevice.Info info : MidiSystem.getMidiDeviceInfo()) {
      if (info.getName().indexOf("nanoKONTROL2") >= 0 ||
          info.getDescription().indexOf("nanoKONTROL2") >= 0) {
        MidiDevice device = null;
        debug("Trying to open MIDI device (for " + (forInput ? "input" : "output") + "): " + info.getName() + " :: " + info.getDescription());
        try {
          device = MidiSystem.getMidiDevice(info);
          if (!device.isOpen()) {
            debug("  opening the device...");
            device.open();
          }

          if (forInput && device.getMaxTransmitters() != 0) {  // -1 means unlimited. only == 0 is bad.
            debug("  setting THIS as the receiver...");
            device.getTransmitter().setReceiver(this); // Wire us up to this device, so our #send() method is called.
            return device; // Return it only so we can close() it when we're done.
          }
          else if (!forInput && device.getMaxReceivers() != 0) {  // -1 means unlimited. only == 0 is bad.
            debug("  using this device for output!");
            // Nothing to do; we'll send messages to it ourselves.
            return device; // Return it so we can send messages to it, and close() it when we're done.
          }
        }
        catch(MidiUnavailableException x) {
          System.err.println("Tried to connect to this Midi device: " + device + " but it looks like Midi is unavailable");
          x.printStackTrace();
          return null;
        }
      }
    }
    System.err.println("Couldn't find the korg nanoKontrol2!");
    return null;
  }

  private void debug(String message) {
    if (this.debug) {
      System.out.println(message);
    }
  }
}
