// SPDX-License-Identifier: MIT
#include "driver.h"

#include "backend.h"
#include "v4l2_probe.h"
#include "va_stubs.h"

/* This string is shown by vainfo and helps distinguish this backend in logs. */
#define VENUS_VENDOR_STRING \
    "Qualcomm Venus stateful V4L2 VA-API backend 0.12.0"
#define VENUS_INIT_NAME(major, minor) \
    __vaDriverInit_1_0
#define VENUS_PUBLIC __attribute__((visibility("default")))

VAStatus venus_driver_init(VADriverContextP context)
{
    struct venus_capabilities capabilities;
    VAStatus status;
    void *backend = NULL;
    int result;

    if (!context || !context->vtable)
        return VA_STATUS_ERROR_INVALID_PARAMETER;

    /* Probe before publishing the VA table so unsupported hosts fail early. */
    result = venus_v4l2_probe(&capabilities);
    if (result < 0)
        return VA_STATUS_ERROR_OPERATION_FAILED;

    status = venus_backend_create(&capabilities, &backend);
    if (status != VA_STATUS_SUCCESS)
        return status;

    context->pDriverData = backend;
    context->version_major = 1;
    context->version_minor = 0;
    context->max_profiles = 7;
    context->max_entrypoints = 2;
    context->max_attributes = 8;
    context->max_image_formats = 2;
    context->max_subpic_formats = 1;
    context->max_display_attributes = 1;
    context->str_vendor = VENUS_VENDOR_STRING;

    venus_vtable_init(context->vtable);
    venus_backend_fill_vtable(context->vtable);
    return VA_STATUS_SUCCESS;
}

VENUS_PUBLIC VAStatus
VENUS_INIT_NAME(1, 0)(
    VADriverContextP context)
{
    return venus_driver_init(context);
}
