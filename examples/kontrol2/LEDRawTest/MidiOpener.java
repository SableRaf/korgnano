import javax.sound.midi.MidiDevice;
import javax.sound.midi.MidiUnavailableException;

/** Opens a MidiDevice without triggering Processing's 'open' keyword rewrite. */
public class MidiOpener {
  public static void openDevice(MidiDevice dev) {
    if (dev.isOpen()) return;
    try {
      dev.open();
    } catch (MidiUnavailableException e) {
      System.out.println("MidiOpener: " + e);
    }
  }
}
