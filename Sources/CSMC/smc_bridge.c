#include "smc_bridge.h"
#include <string.h>

uint32_t SMCBridgeFourCC(const char *name) {
    uint32_t result = 0;
    size_t len = name ? strlen(name) : 0;
    for (size_t i = 0; i < 4; i++) {
        result <<= 8;
        if (i < len) {
            result |= (uint8_t)name[i];
        }
    }
    return result;
}

void SMCBridgeFourCCString(uint32_t value, char out[5]) {
    out[0] = (char)((value >> 24) & 0xFF);
    out[1] = (char)((value >> 16) & 0xFF);
    out[2] = (char)((value >> 8) & 0xFF);
    out[3] = (char)(value & 0xFF);
    out[4] = '\0';
    for (int i = 0; i < 4; i++) {
        if (out[i] < 32 || out[i] > 126) out[i] = '?';
    }
}

kern_return_t SMCBridgeOpen(io_connect_t *conn) {
    if (!conn) return KERN_FAILURE;
    *conn = 0;
    io_service_t service = IOServiceGetMatchingService(
        kIOMainPortDefault,
        IOServiceMatching("AppleSMC")
    );
    if (service == 0) {
        return KERN_FAILURE;
    }
    kern_return_t kr = IOServiceOpen(service, mach_task_self_, 0, conn);
    IOObjectRelease(service);
    return kr;
}

void SMCBridgeClose(io_connect_t conn) {
    if (conn) {
        IOServiceClose(conn);
    }
}

kern_return_t SMCBridgeCall(
    io_connect_t conn,
    SMCBridgeKeyData *input,
    SMCBridgeKeyData *output
) {
    if (!conn || !input || !output) return KERN_FAILURE;
    size_t outSize = sizeof(SMCBridgeKeyData);
    return IOConnectCallStructMethod(
        conn,
        kSMCBridgeKernelIndex,
        input,
        sizeof(SMCBridgeKeyData),
        output,
        &outSize
    );
}

int SMCBridgeGetKeyInfo(
    io_connect_t conn,
    const char *key,
    uint32_t *outSize,
    uint32_t *outType
) {
    SMCBridgeKeyData input;
    SMCBridgeKeyData output;
    memset(&input, 0, sizeof(input));
    memset(&output, 0, sizeof(output));

    input.key = SMCBridgeFourCC(key);
    input.data8 = kSMCBridgeReadKeyInfo;

    kern_return_t kr = SMCBridgeCall(conn, &input, &output);
    if (kr != KERN_SUCCESS) {
        return -1;
    }
    if (outSize) *outSize = output.keyInfo.dataSize;
    if (outType) *outType = output.keyInfo.dataType;
    if (output.keyInfo.dataSize == 0 || output.keyInfo.dataSize > 32) {
        return -2;
    }
    return 0;
}

int SMCBridgeRead(
    io_connect_t conn,
    const char *key,
    uint8_t *outBytes,
    uint32_t *outLen,
    uint32_t *outType
) {
    uint32_t size = 0;
    uint32_t type = 0;
    if (SMCBridgeGetKeyInfo(conn, key, &size, &type) != 0) {
        return -1;
    }

    SMCBridgeKeyData input;
    SMCBridgeKeyData output;
    memset(&input, 0, sizeof(input));
    memset(&output, 0, sizeof(output));

    input.key = SMCBridgeFourCC(key);
    input.keyInfo.dataSize = size;
    input.data8 = kSMCBridgeReadBytes;

    kern_return_t kr = SMCBridgeCall(conn, &input, &output);
    if (kr != KERN_SUCCESS) {
        return -2;
    }

    uint32_t n = size;
    if (outLen && *outLen > 0 && *outLen < n) {
        n = *outLen;
    }
    if (outBytes) {
        memcpy(outBytes, output.bytes, n);
    }
    if (outLen) *outLen = n;
    if (outType) *outType = type;
    return 0;
}

int SMCBridgeWrite(
    io_connect_t conn,
    const char *key,
    const uint8_t *bytes,
    uint32_t len,
    kern_return_t *outIOReturn,
    uint8_t *outSMCResult
) {
    uint32_t size = 0;
    uint32_t type = 0;
    if (SMCBridgeGetKeyInfo(conn, key, &size, &type) != 0) {
        if (outIOReturn) *outIOReturn = KERN_FAILURE;
        return -1;
    }
    if (len > size) len = size;

    SMCBridgeKeyData input;
    SMCBridgeKeyData output;
    memset(&input, 0, sizeof(input));
    memset(&output, 0, sizeof(output));

    input.key = SMCBridgeFourCC(key);
    input.keyInfo.dataSize = size;
    input.data8 = kSMCBridgeWriteBytes;
    if (bytes && len > 0) {
        memcpy(input.bytes, bytes, len);
    }

    kern_return_t kr = SMCBridgeCall(conn, &input, &output);
    if (outIOReturn) *outIOReturn = kr;
    if (outSMCResult) *outSMCResult = output.result;

    if (kr != KERN_SUCCESS) {
        return -2;
    }
    /* SMC result 0 = success; 非 0 表示 SMC 拒绝 */
    if (output.result != 0) {
        return -3;
    }
    return 0;
}

size_t SMCBridgeStructSize(void) {
    return sizeof(SMCBridgeKeyData);
}
