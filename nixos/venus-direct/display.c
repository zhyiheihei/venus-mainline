#define _GNU_SOURCE
#include <drm_fourcc.h>
#include <err.h>
#include <errno.h>
#include <fcntl.h>
#include <poll.h>
#include <signal.h>
#include <stdbool.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <sys/mman.h>
#include <sys/socket.h>
#include <sys/wait.h>
#include <unistd.h>
#include <wayland-client.h>
#include "linux-dmabuf-v1.h"
#include "viewporter.h"
#include "xdg-shell.h"
#include "protocol.h"

static struct wl_display *display;
static struct wl_compositor *compositor;
static struct wl_subcompositor *subcompositor;
static struct wl_shm *shm;
static struct wl_seat *seat;
static struct wl_touch *touch;
static struct xdg_wm_base *shell;
static struct zwp_linux_dmabuf_v1 *dmabuf;
static struct wp_viewporter *viewporter;
static struct wl_surface *root, *video;
static struct wl_subsurface *child;
static struct wp_viewport *background, *viewport;
static int channel, width, height, vw, vh;
static struct frame current;
static bool configured;
static int active[10];
static unsigned fingers;

static void notify(int type, int id, int x, int y) {
    struct event e = {type, id, x, y};
    if (send(channel, &e, sizeof e, MSG_NOSIGNAL | MSG_DONTWAIT) != sizeof e) err(1, "display event");
}

static void cancel(void *data, struct wl_touch *t) {
    if (fingers) notify(CANCEL, 0, 0, 0);
    fingers = 0;
}

static void position(int type, int slot, wl_fixed_t x, wl_fixed_t y) {
    double u = wl_fixed_to_double(x) / vw, v = wl_fixed_to_double(y) / vh;
    double sx[] = {u, v, 1-u, 1-v}, sy[] = {v, 1-u, 1-v, u};
    int px = sx[current.rotation] * current.width, py = sy[current.rotation] * current.height;
    if (px < 0) px = 0;
    if (py < 0) py = 0;
    if (px >= (int)current.width) px = current.width - 1;
    if (py >= (int)current.height) py = current.height - 1;
    notify(type, slot, px, py);
}

static void down(void *data, struct wl_touch *t, uint32_t serial, uint32_t time,
                 struct wl_surface *surface, int32_t id, wl_fixed_t x, wl_fixed_t y) {
    if (surface != video || !vw || !vh) return;
    for (int i = 0; i < 10; i++) {
        if (fingers & (1u << i)) continue;
        active[i] = id;
        fingers |= 1u << i;
        position(DOWN, i, x, y);
        break;
    }
}

static void motion(void *data, struct wl_touch *t, uint32_t time, int32_t id, wl_fixed_t x, wl_fixed_t y) {
    for (int i = 0; i < 10; i++)
        if ((fingers & (1u << i)) && active[i] == id) position(MOVE, i, x, y);
}

static void up(void *data, struct wl_touch *t, uint32_t serial, uint32_t time, int32_t id) {
    for (int i = 0; i < 10; i++) {
        if (!(fingers & (1u << i)) || active[i] != id) continue;
        fingers &= ~(1u << i);
        notify(UP, i, 0, 0);
    }
}

static void touch_frame(void *data, struct wl_touch *t) {}
static const struct wl_touch_listener touch_events = {
    .down = down, .up = up, .motion = motion, .frame = touch_frame, .cancel = cancel,
};

static void capabilities(void *data, struct wl_seat *s, uint32_t caps) {
    if ((caps & WL_SEAT_CAPABILITY_TOUCH) && !touch) {
        touch = wl_seat_get_touch(s);
        wl_touch_add_listener(touch, &touch_events, NULL);
    } else if (!(caps & WL_SEAT_CAPABILITY_TOUCH) && touch) {
        cancel(NULL, touch);
        wl_touch_release(touch);
        touch = NULL;
    }
}
static void seat_name(void *data, struct wl_seat *s, const char *name) {}
static const struct wl_seat_listener seat_events = {.capabilities = capabilities, .name = seat_name};

static void global(void *data, struct wl_registry *r, uint32_t name, const char *iface, uint32_t version) {
#define BIND(var, type, v) if (!strcmp(iface, type##_interface.name) && version >= v) \
    var = wl_registry_bind(r, name, &type##_interface, v)
    BIND(compositor, wl_compositor, 4);
    BIND(subcompositor, wl_subcompositor, 1);
    BIND(shm, wl_shm, 1);
    BIND(shell, xdg_wm_base, 1);
    BIND(viewporter, wp_viewporter, 1);
    BIND(dmabuf, zwp_linux_dmabuf_v1, 3);
    BIND(seat, wl_seat, 5);
#undef BIND
}
static void removed(void *data, struct wl_registry *r, uint32_t name) {}
static const struct wl_registry_listener registry_events = {.global = global, .global_remove = removed};
static void ping(void *data, struct xdg_wm_base *base, uint32_t serial) { xdg_wm_base_pong(base, serial); }
static const struct xdg_wm_base_listener shell_events = {.ping = ping};

static void layout(void) {
    int w = current.rotation & 1 ? current.height : current.width;
    int h = current.rotation & 1 ? current.width : current.height;
    vw = width;
    vh = width * h / w;
    if (vh > height) {
        vh = height;
        vw = height * w / h;
    }
    wl_surface_set_buffer_transform(video, current.rotation);
    wp_viewport_set_destination(viewport, vw, vh);
    wl_subsurface_set_position(child, (width - vw) / 2, (height - vh) / 2);
}

static void configure(void *data, struct xdg_surface *surface, uint32_t serial) {
    xdg_surface_ack_configure(surface, serial);
    if (!width || !height) errx(1, "Cage supplied no output size");
    wp_viewport_set_destination(background, width, height);
    if (current.width) {
        layout();
        wl_surface_commit(video);
        wl_surface_commit(root);
    }
    configured = true;
}
static const struct xdg_surface_listener surface_events = {.configure = configure};
static void resize(void *data, struct xdg_toplevel *t, int32_t w, int32_t h, struct wl_array *states) {
    if (w && h) { width = w; height = h; }
}
static void quit(void *data, struct xdg_toplevel *t) { exit(0); }
static const struct xdg_toplevel_listener window_events = {.configure = resize, .close = quit};

static void roundtrip(void) {
    if (wl_display_roundtrip(display) < 0) err(1, "Wayland roundtrip");
}

static void setup(bool probe) {
    display = wl_display_connect(NULL);
    if (!display) err(1, "Wayland connect");
    struct wl_registry *registry = wl_display_get_registry(display);
    wl_registry_add_listener(registry, &registry_events, NULL);
    roundtrip();
    if (!compositor || !subcompositor || !shm || !shell || !viewporter || !dmabuf || !seat)
        errx(1, "missing required Wayland globals");
    xdg_wm_base_add_listener(shell, &shell_events, NULL);
    wl_seat_add_listener(seat, &seat_events, NULL);
    roundtrip();
    fprintf(stderr, "venus-direct: Wayland DMA-BUF v3, touch=%d\n", !!touch);
    if (probe) return;
    root = wl_compositor_create_surface(compositor);
    video = wl_compositor_create_surface(compositor);
    child = wl_subcompositor_get_subsurface(subcompositor, video, root);
    background = wp_viewporter_get_viewport(viewporter, root);
    viewport = wp_viewporter_get_viewport(viewporter, video);
    struct xdg_surface *surface = xdg_wm_base_get_xdg_surface(shell, root);
    xdg_surface_add_listener(surface, &surface_events, NULL);
    struct xdg_toplevel *window = xdg_surface_get_toplevel(surface);
    xdg_toplevel_add_listener(window, &window_events, NULL);
    xdg_toplevel_set_title(window, "reDroid");
    xdg_toplevel_set_fullscreen(window, NULL);
    wl_surface_commit(root);
    while (!configured) roundtrip();
    int fd = memfd_create("background", MFD_CLOEXEC);
    if (fd < 0 || ftruncate(fd, 4)) err(1, "background");
    struct wl_shm_pool *pool = wl_shm_create_pool(shm, fd, 4);
    struct wl_buffer *black = wl_shm_pool_create_buffer(pool, 0, 1, 1, 4, WL_SHM_FORMAT_XRGB8888);
    wl_shm_pool_destroy(pool);
    close(fd);
    wl_surface_attach(root, black, 0, 0);
    wl_surface_damage_buffer(root, 0, 0, 1, 1);
}

static void released(void *data, struct wl_buffer *buffer) {
    wl_buffer_destroy(buffer);
    notify(RELEASE, (uintptr_t)data, 0, 0);
}
static const struct wl_buffer_listener buffer_events = {.release = released};

static void present(bool probe) {
    struct frame f;
    struct iovec iov = {&f, sizeof f};
    union { struct cmsghdr align; char data[CMSG_SPACE(sizeof(int))]; } ctl;
    struct msghdr msg = {.msg_iov = &iov, .msg_iovlen = 1, .msg_control = ctl.data, .msg_controllen = sizeof ctl};
    ssize_t n = recvmsg(channel, &msg, MSG_CMSG_CLOEXEC);
    if (n < 0) err(1, "recvmsg");
    if (!n) errx(1, "Android display disconnected");
    struct cmsghdr *c = CMSG_FIRSTHDR(&msg);
    if (n != sizeof f || (msg.msg_flags & (MSG_TRUNC | MSG_CTRUNC)) || !c || c->cmsg_level != SOL_SOCKET ||
        c->cmsg_type != SCM_RIGHTS || c->cmsg_len != CMSG_LEN(sizeof(int)) || !f.width || !f.height ||
        f.width > 8192 || f.height > 8192 || f.rotation > 3 || f.stride < f.width * 4 ||
        (f.format != 1 && f.format != 2)) errx(1, "invalid GBM frame");
    int fd;
    memcpy(&fd, CMSG_DATA(c), sizeof fd);
    struct zwp_linux_buffer_params_v1 *p = zwp_linux_dmabuf_v1_create_params(dmabuf);
    zwp_linux_buffer_params_v1_add(p, fd, 0, 0, f.stride, f.modifier >> 32, f.modifier);
    close(fd);
    uint32_t format = f.format == 1 ? DRM_FORMAT_ABGR8888 : DRM_FORMAT_XBGR8888;
    struct wl_buffer *buffer = zwp_linux_buffer_params_v1_create_immed(p, f.width, f.height, format, 0);
    zwp_linux_buffer_params_v1_destroy(p);
    wl_buffer_add_listener(buffer, &buffer_events, (void *)(uintptr_t)f.id);
    if (f.width != current.width || f.height != current.height || f.rotation != current.rotation) {
        cancel(NULL, touch);
        current = f;
        if (!probe) layout();
        fprintf(stderr, "venus-direct: %ux%u stride=%u format=%.4s modifier=%#llx rotation=%u viewport=%dx%d\n",
                f.width, f.height, f.stride, (char *)&format, (unsigned long long)f.modifier, f.rotation, vw, vh);
    }
    if (probe) {
        roundtrip();
        wl_buffer_destroy(buffer);
        roundtrip();
        notify(RELEASE, f.id, 0, 0);
        fprintf(stderr, "venus-direct: DMA-BUF import OK (not mapped)\n");
        return;
    }
    wl_surface_attach(video, buffer, 0, 0);
    wl_surface_damage_buffer(video, 0, 0, f.width, f.height);
    wl_surface_commit(video);
    wl_surface_commit(root);
}

int main(int argc, char **argv) {
    bool probe = argc > 1 && !strcmp(argv[1], "--probe");
    int cmd = probe ? 2 : 1;
    if (argc <= cmd) errx(1, "usage: venus-direct [--probe] command ...");
    setup(probe);
    int pair[2];
    if (socketpair(AF_UNIX, SOCK_SEQPACKET | SOCK_CLOEXEC, 0, pair)) err(1, "socketpair");
    pid_t pid = fork();
    if (pid < 0) err(1, "fork");
    if (!pid) {
        close(pair[0]);
        if (dup2(pair[1], 3) < 0 || fcntl(3, F_SETFD, 0)) err(1, "dup2");
        execvp(argv[cmd], argv + cmd);
        err(1, "exec");
    }
    close(pair[1]);
    channel = pair[0];
    struct pollfd fds[] = {{wl_display_get_fd(display), POLLIN, 0}, {channel, POLLIN, 0}};
    bool first = true;
    for (;;) {
        if (wl_display_dispatch_pending(display) < 0) err(1, "Wayland dispatch");
        fds[0].events = POLLIN;
        if (wl_display_flush(display) < 0) {
            if (errno != EAGAIN) err(1, "Wayland flush");
            fds[0].events |= POLLOUT;
        }
        int n = poll(fds, 2, first ? 15000 : -1);
        if (n < 0 && errno == EINTR) continue;
        if (n < 0) err(1, "poll");
        if (!n) errx(1, "first frame timeout");
        if ((fds[0].revents & (POLLIN | POLLHUP | POLLERR)) && wl_display_dispatch(display) < 0)
            err(1, "Wayland disconnected");
        if (fds[1].revents) {
            present(probe);
            first = false;
            if (probe) break;
        }
    }
    shutdown(channel, SHUT_RDWR);
    close(channel);
    int status;
    if (waitpid(pid, &status, 0) < 0) err(1, "waitpid");
    return !WIFEXITED(status) || WEXITSTATUS(status) != 0;
}
