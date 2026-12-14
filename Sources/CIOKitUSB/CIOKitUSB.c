#include "CIOKitUSB.h"

#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <IOKit/IOKitLib.h>
#include <IOKit/IOCFPlugIn.h>
#include <IOKit/usb/IOUSBLib.h>

struct SwiftMTPUSBHandle {
    IOUSBDeviceInterface300 **dev;
    IOUSBInterfaceInterface300 **iface;
    uint8_t bulk_in_pipe;
    uint8_t bulk_out_pipe;
    uint16_t bulk_in_max_packet;
    uint16_t bulk_out_max_packet;
};

static void set_error(char *buf, size_t len, const char *msg) {
    if (buf && len > 0) {
        snprintf(buf, len, "%s", msg ? msg : "Unknown USB error");
    }
}

static bool query_device_interface(io_service_t service, IOUSBDeviceInterface300 ***out_dev) {
    IOCFPlugInInterface **plugIn = NULL;
    SInt32 score = 0;
    kern_return_t kr = IOCreatePlugInInterfaceForService(
        service,
        kIOUSBDeviceUserClientTypeID,
        kIOCFPlugInInterfaceID,
        &plugIn,
        &score
    );
    if (kr != KERN_SUCCESS || !plugIn) {
        return false;
    }

    HRESULT hr = (*plugIn)->QueryInterface(
        plugIn,
        CFUUIDGetUUIDBytes(kIOUSBDeviceInterfaceID300),
        (LPVOID *)out_dev
    );
    (*plugIn)->Release(plugIn);
    return hr == S_OK && *out_dev != NULL;
}

static bool query_usb_interface(io_service_t service, IOUSBInterfaceInterface300 ***out_iface) {
    IOCFPlugInInterface **plugIn = NULL;
    SInt32 score = 0;
    kern_return_t kr = IOCreatePlugInInterfaceForService(
        service,
        kIOUSBInterfaceUserClientTypeID,
        kIOCFPlugInInterfaceID,
        &plugIn,
        &score
    );
    if (kr != KERN_SUCCESS || !plugIn) {
        return false;
    }

    HRESULT hr = (*plugIn)->QueryInterface(
        plugIn,
        CFUUIDGetUUIDBytes(kIOUSBInterfaceInterfaceID300),
        (LPVOID *)out_iface
    );
    (*plugIn)->Release(plugIn);
    return hr == S_OK && *out_iface != NULL;
}

static bool is_mtp_candidate_interface(IOUSBInterfaceInterface300 **iface, bool strict_ptp_only) {
    UInt8 cls = 0, sub = 0, proto = 0;
    if ((*iface)->GetInterfaceClass(iface, &cls) != kIOReturnSuccess) return false;
    if ((*iface)->GetInterfaceSubClass(iface, &sub) != kIOReturnSuccess) return false;
    if ((*iface)->GetInterfaceProtocol(iface, &proto) != kIOReturnSuccess) return false;

    // Standard Still Image / PTP / MTP interface: Class 6, SubClass 1, Protocol 1
    if (cls == 6 && sub == 1 && proto == 1) {
        return true;
    }
    if (strict_ptp_only) {
        return false;
    }
    // Exclude ADB (Class 0xFF, SubClass 0x42, Protocol 0x01)
    if (cls == 0xFF && sub == 0x42 && proto == 0x01) {
        return false;
    }
    // Vendor-specific MTP interfaces (e.g., some Android OEMs)
    if (cls == 0xFF) {
        UInt8 numEndpoints = 0;
        if ((*iface)->GetNumEndpoints(iface, &numEndpoints) == kIOReturnSuccess && numEndpoints >= 3) {
            return true;
        }
    }
    return false;
}

static bool find_bulk_pipes(
    IOUSBInterfaceInterface300 **iface,
    uint8_t *out_in_pipe,
    uint16_t *out_in_max,
    uint8_t *out_out_pipe,
    uint16_t *out_out_max
) {
    UInt8 numEndpoints = 0;
    if ((*iface)->GetNumEndpoints(iface, &numEndpoints) != kIOReturnSuccess) {
        return false;
    }

    bool found_in = false;
    bool found_out = false;

    for (UInt8 pipe = 1; pipe <= numEndpoints; pipe++) {
        UInt8 direction = 0, number = 0, transferType = 0, interval = 0;
        UInt16 maxPacket = 0;
        IOReturn kr = (*iface)->GetPipeProperties(
            iface, pipe, &direction, &number, &transferType, &maxPacket, &interval
        );
        if (kr != kIOReturnSuccess) continue;

        if (transferType == kUSBBulk) {
            if (direction == kUSBIn && !found_in) {
                *out_in_pipe = pipe;
                *out_in_max = maxPacket;
                found_in = true;
            } else if (direction == kUSBOut && !found_out) {
                *out_out_pipe = pipe;
                *out_out_max = maxPacket;
                found_out = true;
            }
        }
    }
    return found_in && found_out;
}

static SwiftMTPUSBHandle *try_open_device(io_service_t dev_service, bool strict_ptp_only, SwiftMTPUSBDeviceSummary *summary) {
    IOUSBDeviceInterface300 **dev = NULL;
    if (!query_device_interface(dev_service, &dev)) {
        return NULL;
    }

    IOReturn kr = (*dev)->USBDeviceOpen(dev);
    if (kr == kIOReturnExclusiveAccess) {
        kr = (*dev)->USBDeviceOpenSeize(dev);
    }
    if (kr != kIOReturnSuccess) {
        (*dev)->Release(dev);
        return NULL;
    }

    // Ensure a configuration is active
    UInt8 numConfigs = 0;
    if ((*dev)->GetNumberOfConfigurations(dev, &numConfigs) == kIOReturnSuccess && numConfigs > 0) {
        IOUSBConfigurationDescriptorPtr configDesc = NULL;
        if ((*dev)->GetConfigurationDescriptorPtr(dev, 0, &configDesc) == kIOReturnSuccess && configDesc) {
            UInt8 currentConfig = 0;
            if ((*dev)->GetConfiguration(dev, &currentConfig) != kIOReturnSuccess || currentConfig == 0) {
                (*dev)->SetConfiguration(dev, configDesc->bConfigurationValue);
            }
        }
    }

    IOUSBFindInterfaceRequest req;
    req.bInterfaceClass = kIOUSBFindInterfaceDontCare;
    req.bInterfaceSubClass = kIOUSBFindInterfaceDontCare;
    req.bInterfaceProtocol = kIOUSBFindInterfaceDontCare;
    req.bAlternateSetting = kIOUSBFindInterfaceDontCare;

    io_iterator_t iface_iter = 0;
    if ((*dev)->CreateInterfaceIterator(dev, &req, &iface_iter) != kIOReturnSuccess) {
        (*dev)->USBDeviceClose(dev);
        (*dev)->Release(dev);
        return NULL;
    }

    io_service_t iface_service = 0;
    while ((iface_service = IOIteratorNext(iface_iter)) != 0) {
        IOUSBInterfaceInterface300 **iface = NULL;
        if (query_usb_interface(iface_service, &iface)) {
            if (is_mtp_candidate_interface(iface, strict_ptp_only)) {
                IOReturn ikr = (*iface)->USBInterfaceOpen(iface);
                if (ikr == kIOReturnExclusiveAccess) {
                    ikr = (*iface)->USBInterfaceOpenSeize(iface);
                }
                if (ikr == kIOReturnSuccess) {
                    uint8_t in_pipe = 0, out_pipe = 0;
                    uint16_t in_max = 512, out_max = 512;
                    if (find_bulk_pipes(iface, &in_pipe, &in_max, &out_pipe, &out_max)) {
                        UInt16 vid = 0, pid = 0;
                        (*dev)->GetDeviceVendor(dev, &vid);
                        (*dev)->GetDeviceProduct(dev, &pid);

                        if (summary) {
                            summary->vendor_id = vid;
                            summary->product_id = pid;
                            summary->bulk_in_max_packet = in_max;
                            summary->bulk_out_max_packet = out_max;
                        }

                        SwiftMTPUSBHandle *h = calloc(1, sizeof(SwiftMTPUSBHandle));
                        h->dev = dev;
                        h->iface = iface;
                        h->bulk_in_pipe = in_pipe;
                        h->bulk_out_pipe = out_pipe;
                        h->bulk_in_max_packet = in_max;
                        h->bulk_out_max_packet = out_max;

                        IOObjectRelease(iface_service);
                        IOObjectRelease(iface_iter);
                        return h;
                    }
                    (*iface)->USBInterfaceClose(iface);
                }
            }
            (*iface)->Release(iface);
        }
        IOObjectRelease(iface_service);
    }

    IOObjectRelease(iface_iter);
    (*dev)->USBDeviceClose(dev);
    (*dev)->Release(dev);
    return NULL;
}

SwiftMTPUSBHandle *swiftmtp_usb_open_first(
    SwiftMTPUSBDeviceSummary *out_summary,
    char *err_buf,
    size_t err_buf_len
) {
    for (int pass = 0; pass < 2; pass++) {
        bool strict = (pass == 0);
        CFMutableDictionaryRef matching = IOServiceMatching(kIOUSBDeviceClassName);
        if (!matching) {
            set_error(err_buf, err_buf_len, "Failed to create IOKit USB matching dictionary");
            return NULL;
        }

        io_iterator_t iter = 0;
        kern_return_t kr = IOServiceGetMatchingServices(kIOMainPortDefault, matching, &iter);
        if (kr != KERN_SUCCESS) {
            set_error(err_buf, err_buf_len, "Failed to enumerate USB devices");
            return NULL;
        }

        io_service_t dev_service = 0;
        while ((dev_service = IOIteratorNext(iter)) != 0) {
            SwiftMTPUSBHandle *h = try_open_device(dev_service, strict, out_summary);
            IOObjectRelease(dev_service);
            if (h) {
                IOObjectRelease(iter);
                return h;
            }
        }
        IOObjectRelease(iter);
    }

    set_error(err_buf, err_buf_len, "No Android MTP device found. Connect your phone via USB and choose File Transfer (MTP).");
    return NULL;
}

void swiftmtp_usb_close(SwiftMTPUSBHandle *handle) {
    if (!handle) return;
    if (handle->iface) {
        (*handle->iface)->USBInterfaceClose(handle->iface);
        (*handle->iface)->Release(handle->iface);
        handle->iface = NULL;
    }
    if (handle->dev) {
        (*handle->dev)->USBDeviceClose(handle->dev);
        (*handle->dev)->Release(handle->dev);
        handle->dev = NULL;
    }
    free(handle);
}

int32_t swiftmtp_usb_write_bulk(
    SwiftMTPUSBHandle *handle,
    const void *data,
    uint32_t length,
    uint32_t timeout_ms
) {
    if (!handle || !handle->iface) return kIOReturnNotOpen;
    IOReturn kr = (*handle->iface)->WritePipeTO(
        handle->iface,
        handle->bulk_out_pipe,
        (void *)data,
        length,
        timeout_ms,
        timeout_ms
    );
    return (int32_t)kr;
}

int32_t swiftmtp_usb_read_bulk(
    SwiftMTPUSBHandle *handle,
    void *buffer,
    uint32_t buffer_length,
    uint32_t *out_read,
    uint32_t timeout_ms
) {
    if (!handle || !handle->iface) return kIOReturnNotOpen;
    UInt32 size = buffer_length;
    IOReturn kr = (*handle->iface)->ReadPipeTO(
        handle->iface,
        handle->bulk_in_pipe,
        buffer,
        &size,
        timeout_ms,
        timeout_ms
    );
    *out_read = (uint32_t)size;
    return (int32_t)kr;
}

int32_t swiftmtp_usb_clear_stalls(SwiftMTPUSBHandle *handle) {
    if (!handle || !handle->iface) return kIOReturnNotOpen;
    (*handle->iface)->ClearPipeStallBothEnds(handle->iface, handle->bulk_in_pipe);
    (*handle->iface)->ClearPipeStallBothEnds(handle->iface, handle->bulk_out_pipe);
    return 0;
}
