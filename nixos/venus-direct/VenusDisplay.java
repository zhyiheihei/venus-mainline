import android.graphics.Point;
import android.hardware.HardwareBuffer;
import android.hardware.SyncFence;
import android.hardware.display.DisplayManager;
import android.hardware.display.VirtualDisplay;
import android.media.Image;
import android.media.ImageReader;
import android.os.Handler;
import android.os.Looper;
import android.os.SystemClock;
import android.util.SparseArray;
import android.view.Display;
import android.view.InputDevice;
import android.view.InputEvent;
import android.view.MotionEvent;
import android.view.Surface;

import java.io.IOException;
import java.lang.reflect.Method;
import java.time.Duration;
import java.util.ArrayList;

public final class VenusDisplay implements DisplayManager.DisplayListener {
    private static native int sendFrame(HardwareBuffer buffer, int id, int rotation);
    private static native boolean receive(int[] event);

    private final Handler handler = new Handler(Looper.myLooper());
    private final SparseArray<Image> held = new SparseArray<>();
    private final ArrayList<MotionEvent.PointerProperties> pointers = new ArrayList<>();
    private final ArrayList<MotionEvent.PointerCoords> coords = new ArrayList<>();
    private final Display display;
    private final Object input;
    private final Method inject;
    private VirtualDisplay mirror;
    private ImageReader reader;
    private int rotation, serial;
    private long downTime;

    private VenusDisplay() throws Exception {
        Class<?> im = Class.forName("android.hardware.input.InputManagerGlobal");
        input = im.getMethod("getInstance").invoke(null);
        inject = im.getMethod("injectInputEvent", InputEvent.class, int.class);
        Class<?> dm = Class.forName("android.hardware.display.DisplayManagerGlobal");
        Object manager = dm.getMethod("getInstance").invoke(null);
        display = (Display) dm.getMethod("getRealDisplay", int.class).invoke(manager, 0);
        dm.getMethod("registerDisplayListener", DisplayManager.DisplayListener.class, Handler.class, long.class)
                .invoke(manager, this, handler, 4L);
        configure();
    }

    private void configure() throws Exception {
        Point size = new Point();
        display.getRealSize(size);
        int r = display.getRotation();
        if (reader != null && rotation == r && reader.getWidth() == size.x && reader.getHeight() == size.y) return;
        if (reader != null) {
            if (!pointers.isEmpty()) touch(4, 0, 0, 0);
            mirror.release();
            reader.close();
            held.clear();
        }
        rotation = r;
        reader = new ImageReader.Builder(size.x, size.y).setMaxImages(5)
                .setDefaultHardwareBufferFormat(HardwareBuffer.RGBA_8888)
                .setUsage(HardwareBuffer.USAGE_GPU_SAMPLED_IMAGE).build();
        reader.setOnImageAvailableListener(this::frame, handler);
        mirror = (VirtualDisplay) DisplayManager.class.getMethod("createVirtualDisplay", String.class,
                int.class, int.class, int.class, Surface.class)
                .invoke(null, "venus-direct", size.x, size.y, 0, reader.getSurface());
        if (mirror == null) throw new IOException("cannot mirror display 0");
        System.err.println("venus-direct: " + size.x + "x" + size.y + " rotation=" + rotation);
    }

    @Override public void onDisplayAdded(int id) {}
    @Override public void onDisplayRemoved(int id) {}
    @Override public void onDisplayChanged(int id) {
        if (id != 0) return;
        try {
            configure();
        } catch (Exception e) {
            throw new IllegalStateException(e);
        }
    }

    private void frame(ImageReader source) {
        if (reader != source || held.size() >= 3) return;
        Image image = source.acquireLatestImage();
        if (image == null) return;
        try (SyncFence fence = image.getFence(); HardwareBuffer buffer = image.getHardwareBuffer()) {
            if (fence.isValid() && !fence.await(Duration.ofSeconds(1))) throw new IOException("acquire fence timeout");
            int status = sendFrame(buffer, ++serial, rotation);
            if (status != 0) throw new IOException("send DMA-BUF errno=" + status);
            held.put(serial, image);
        } catch (IOException e) {
            image.close();
            throw new IllegalStateException(e);
        }
    }

    private void touch(int type, int id, int x, int y) throws ReflectiveOperationException {
        long now = SystemClock.uptimeMillis();
        int index = 0;
        while (index < pointers.size() && pointers.get(index).id != id) index++;
        int action;
        if (type == 4) {
            if (pointers.isEmpty()) return;
            action = MotionEvent.ACTION_CANCEL;
        } else {
            if (type == 1) {
                if (index != pointers.size() || index >= 10) return;
                if (index == 0) downTime = now;
                MotionEvent.PointerProperties pointer = new MotionEvent.PointerProperties();
                pointer.id = id;
                pointer.toolType = MotionEvent.TOOL_TYPE_FINGER;
                pointers.add(pointer);
                coords.add(new MotionEvent.PointerCoords());
                action = index == 0 ? MotionEvent.ACTION_DOWN : MotionEvent.ACTION_POINTER_DOWN | (index << 8);
            } else {
                if (index == pointers.size()) return;
                action = type == 3 ? MotionEvent.ACTION_MOVE : pointers.size() == 1 ? MotionEvent.ACTION_UP
                        : MotionEvent.ACTION_POINTER_UP | (index << 8);
            }
            MotionEvent.PointerCoords point = coords.get(index);
            if (type != 2) {
                point.x = x;
                point.y = y;
            }
            point.pressure = type == 2 ? 0 : 1;
            point.size = 1;
        }
        MotionEvent event = MotionEvent.obtain(downTime, now, action, pointers.size(),
                pointers.toArray(new MotionEvent.PointerProperties[0]), coords.toArray(new MotionEvent.PointerCoords[0]),
                0, 0, 1, 1, 0, 0, InputDevice.SOURCE_TOUCHSCREEN, 0);
        try {
            if (!(boolean) inject.invoke(input, event, 0)) throw new IllegalStateException("input injection failed");
        } finally {
            event.recycle();
        }
        if (type == 2) {
            pointers.remove(index);
            coords.remove(index);
        } else if (type == 4) {
            pointers.clear();
            coords.clear();
        }
    }

    private void event(int[] e) {
        if (e[0] == 0) {
            Image image = held.get(e[1]);
            if (image != null) {
                held.remove(e[1]);
                image.close();
                frame(reader);
            }
        } else {
            try {
                touch(e[0], e[1], e[2], e[3]);
            } catch (ReflectiveOperationException ex) {
                throw new IllegalStateException(ex);
            }
        }
    }

    public static void main(String[] args) throws Exception {
        System.load(args[0]);
        Looper.prepareMainLooper();
        VenusDisplay bridge = new VenusDisplay();
        new Thread(() -> {
            while (true) {
                int[] e = new int[4];
                if (!receive(e)) break;
                bridge.handler.post(() -> bridge.event(e));
            }
            bridge.handler.post(() -> {
                bridge.mirror.release();
                bridge.reader.close();
                System.exit(0);
            });
        }, "venus-events").start();
        Looper.loop();
    }
}
