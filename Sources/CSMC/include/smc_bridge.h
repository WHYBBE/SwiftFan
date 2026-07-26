#ifndef SMC_BRIDGE_H
#define SMC_BRIDGE_H

#include <stdint.h>
#include <stddef.h>
#include <IOKit/IOKitLib.h>

#ifdef __cplusplus
extern "C" {
#endif

/* 与 smcFanControl / VirtualSMC 用户态布局一致 */
typedef struct {
    uint8_t major;
    uint8_t minor;
    uint8_t build;
    uint8_t reserved[1];
    uint16_t release;
} SMCBridgeVersion;

typedef struct {
    uint16_t version;
    uint16_t length;
    uint32_t cpuPLimit;
    uint32_t gpuPLimit;
    uint32_t memPLimit;
} SMCBridgePLimit;

typedef struct {
    uint32_t dataSize;
    uint32_t dataType;
    uint8_t dataAttributes;
} SMCBridgeKeyInfoData;

typedef struct {
    uint32_t key;
    SMCBridgeVersion vers;
    SMCBridgePLimit pLimitData;
    SMCBridgeKeyInfoData keyInfo;
    uint8_t result;
    uint8_t status;
    uint8_t data8;
    uint32_t data32;
    uint8_t bytes[32];
} SMCBridgeKeyData;

enum {
    kSMCBridgeKernelIndex = 2,
    kSMCBridgeReadBytes = 5,
    kSMCBridgeWriteBytes = 6,
    kSMCBridgeReadKeyInfo = 9
};

uint32_t SMCBridgeFourCC(const char *name);
void SMCBridgeFourCCString(uint32_t value, char out[5]);

kern_return_t SMCBridgeOpen(io_connect_t *conn);
void SMCBridgeClose(io_connect_t conn);

kern_return_t SMCBridgeCall(
    io_connect_t conn,
    SMCBridgeKeyData *input,
    SMCBridgeKeyData *output
);

/* 读 key 元信息：成功返回 0，写出 size 与 type FourCC */
int SMCBridgeGetKeyInfo(
    io_connect_t conn,
    const char *key,
    uint32_t *outSize,
    uint32_t *outType
);

/* 读原始字节，outLen 为入出参 */
int SMCBridgeRead(
    io_connect_t conn,
    const char *key,
    uint8_t *outBytes,
    uint32_t *outLen,
    uint32_t *outType
);

/* 写原始字节 */
int SMCBridgeWrite(
    io_connect_t conn,
    const char *key,
    const uint8_t *bytes,
    uint32_t len
);

size_t SMCBridgeStructSize(void);

#ifdef __cplusplus
}
#endif

#endif
