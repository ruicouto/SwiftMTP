#ifndef CIOKIT_USB_H
#define CIOKIT_USB_H

#include <stdint.h>
#include <stdbool.h>
#include <CoreFoundation/CoreFoundation.h>

#ifdef __cplusplus
extern "C" {
#endif

typedef struct SwiftMTPUSBHandle SwiftMTPUSBHandle;

typedef struct {
    uint16_t vendor_id;
    uint16_t product_id;
    uint16_t bulk_in_max_packet;
    uint16_t bulk_out_max_packet;
} SwiftMTPUSBDeviceSummary;

/// Opens the first available MTP-capable USB device interface.
/// Returns NULL if no MTP device is found or if opening fails (writes human-readable error to err_buf).
SwiftMTPUSBHandle * _Nullable swiftmtp_usb_open_first(
    SwiftMTPUSBDeviceSummary * _Nullable out_summary,
    char * _Nullable err_buf,
    size_t err_buf_len
);

void swiftmtp_usb_close(SwiftMTPUSBHandle * _Nullable handle);

/// Returns 0 on success, or non-zero IOReturn on failure.
int32_t swiftmtp_usb_write_bulk(
    SwiftMTPUSBHandle * _Nonnull handle,
    const void * _Nonnull data,
    uint32_t length,
    uint32_t timeout_ms
);

/// Returns 0 on success, or non-zero IOReturn on failure. Updates *out_read with bytes read.
int32_t swiftmtp_usb_read_bulk(
    SwiftMTPUSBHandle * _Nonnull handle,
    void * _Nonnull buffer,
    uint32_t buffer_length,
    uint32_t * _Nonnull out_read,
    uint32_t timeout_ms
);

int32_t swiftmtp_usb_clear_stalls(SwiftMTPUSBHandle * _Nonnull handle);

#ifdef __cplusplus
}
#endif

#endif /* CIOKIT_USB_H */
