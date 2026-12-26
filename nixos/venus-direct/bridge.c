#include <android/hardware_buffer_jni.h>
#include <errno.h>
#include <sys/socket.h>
#include <string.h>
#include <unistd.h>
#include "protocol.h"

struct gbm_handle {
    int version, fds, ints, prime_fd;
    uint32_t magic, api, width, height, format, usage, stride, owner;
    uint64_t modifier, reserved;
};

extern const struct gbm_handle *AHardwareBuffer_getNativeHandle(const AHardwareBuffer *);

JNIEXPORT jint JNICALL Java_VenusDisplay_sendFrame(JNIEnv *env, jclass cls, jobject buffer, jint id, jint rotation) {
    AHardwareBuffer *b = AHardwareBuffer_fromHardwareBuffer(env, buffer);
    if (!b) return EINVAL;
    const struct gbm_handle *h = AHardwareBuffer_getNativeHandle(b);
    if (!h || h->fds != 1 || h->ints != 12 || h->magic != 0x60585350 || h->api != 4 ||
        h->prime_fd < 0 || (h->format != 1 && h->format != 2)) return EPROTO;
    struct frame frame = {id, h->width, h->height, h->stride, h->format, rotation, h->modifier};
    struct iovec iov = {&frame, sizeof frame};
    union { struct cmsghdr align; char data[CMSG_SPACE(sizeof(int))]; } ctl = {0};
    struct msghdr msg = {.msg_iov = &iov, .msg_iovlen = 1, .msg_control = ctl.data, .msg_controllen = sizeof ctl};
    struct cmsghdr *c = CMSG_FIRSTHDR(&msg);
    c->cmsg_level = SOL_SOCKET;
    c->cmsg_type = SCM_RIGHTS;
    c->cmsg_len = CMSG_LEN(sizeof(int));
    memcpy(CMSG_DATA(c), &h->prime_fd, sizeof(int));
    return TEMP_FAILURE_RETRY(sendmsg(3, &msg, MSG_NOSIGNAL)) == sizeof frame ? 0 : errno;
}

JNIEXPORT jboolean JNICALL Java_VenusDisplay_receive(JNIEnv *env, jclass cls, jintArray data) {
    struct event e;
    if (TEMP_FAILURE_RETRY(recv(3, &e, sizeof e, 0)) != sizeof e) return JNI_FALSE;
    (*env)->SetIntArrayRegion(env, data, 0, 4, (const jint[]){e.type, e.id, e.x, e.y});
    return JNI_TRUE;
}
