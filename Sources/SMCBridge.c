#include "SMCBridge.h"
#include <IOKit/IOKitLib.h>
#include <string.h>
#include <stdint.h>

typedef struct {
    char major;
    char minor;
    char build;
    char reserved[1];
    uint16_t release;
} SMCKeyData_vers_t;

typedef struct {
    uint16_t version;
    uint16_t length;
    uint32_t cpuPLimit;
    uint32_t gpuPLimit;
    uint32_t memPLimit;
} SMCKeyData_pLimitData_t;

typedef struct {
    uint32_t dataSize;
    uint32_t dataType;
    uint8_t dataAttributes;
} SMCKeyData_keyInfo_t;

typedef struct {
    uint32_t key;
    SMCKeyData_vers_t vers;
    SMCKeyData_pLimitData_t pLimitData;
    SMCKeyData_keyInfo_t keyInfo;
    uint8_t result;
    uint8_t status;
    uint8_t data8;
    uint32_t data32;
    uint8_t bytes[32];
} SMCKeyData_t;

static io_connect_t g_smc_conn = MACH_PORT_NULL;

static uint32_t smc_fourcc(const char *s) {
    return ((uint32_t)(uint8_t)s[0] << 24) |
           ((uint32_t)(uint8_t)s[1] << 16) |
           ((uint32_t)(uint8_t)s[2] << 8)  |
           (uint32_t)(uint8_t)s[3];
}

static bool smc_ensure_open(void) {
    if (g_smc_conn != MACH_PORT_NULL) {
        return true;
    }
    io_service_t svc = IOServiceGetMatchingService(kIOMainPortDefault, IOServiceMatching("AppleSMC"));
    if (svc == MACH_PORT_NULL) {
        return false;
    }
    kern_return_t kr = IOServiceOpen(svc, mach_task_self(), 0, &g_smc_conn);
    IOObjectRelease(svc);
    if (kr != KERN_SUCCESS) {
        g_smc_conn = MACH_PORT_NULL;
        return false;
    }
    return true;
}

static void smc_reset_conn(void) {
    if (g_smc_conn != MACH_PORT_NULL) {
        IOServiceClose(g_smc_conn);
        g_smc_conn = MACH_PORT_NULL;
    }
}

static bool smc_read_key(const char *keyName, uint32_t *outType, uint32_t *outSize, uint8_t outBytes[32]) {
    if (!smc_ensure_open()) {
        return false;
    }

    uint32_t key = smc_fourcc(keyName);
    SMCKeyData_t inInfo = {0}, outInfo = {0};
    size_t sz = sizeof(SMCKeyData_t);
    inInfo.key = key;
    inInfo.data8 = 9; // kSMCGetKeyInfo

    kern_return_t kr = IOConnectCallStructMethod(g_smc_conn, 2, &inInfo, sizeof(inInfo), &outInfo, &sz);
    if (kr != KERN_SUCCESS) {
        // Reconnect once in case connection went stale after sleep
        smc_reset_conn();
        if (!smc_ensure_open()) return false;
        sz = sizeof(SMCKeyData_t);
        kr = IOConnectCallStructMethod(g_smc_conn, 2, &inInfo, sizeof(inInfo), &outInfo, &sz);
        if (kr != KERN_SUCCESS) return false;
    }
    if (outInfo.result != 0 || outInfo.keyInfo.dataSize == 0 || outInfo.keyInfo.dataSize > 32) {
        return false;
    }

    SMCKeyData_t inRead = {0}, outRead = {0};
    inRead.key = key;
    inRead.keyInfo.dataSize = outInfo.keyInfo.dataSize;
    inRead.data8 = 5; // kSMCReadKey
    sz = sizeof(SMCKeyData_t);
    kr = IOConnectCallStructMethod(g_smc_conn, 2, &inRead, sizeof(inRead), &outRead, &sz);
    if (kr != KERN_SUCCESS || outRead.result != 0) {
        return false;
    }

    *outType = outInfo.keyInfo.dataType;
    *outSize = outInfo.keyInfo.dataSize;
    memcpy(outBytes, outRead.bytes, 32);
    return true;
}

static bool smc_read_float_like(const char *keyName, double *outVal) {
    uint32_t type = 0, size = 0;
    uint8_t bytes[32] = {0};
    if (!smc_read_key(keyName, &type, &size, bytes)) return false;

    if (type == smc_fourcc("flt ") && size == 4) {
        float f = 0;
        memcpy(&f, bytes, 4);
        *outVal = (double)f;
        return true;
    }
    if (type == smc_fourcc("sp78") && size == 2) {
        int16_t raw = (int16_t)(((uint16_t)bytes[0] << 8) | bytes[1]);
        *outVal = (double)raw / 256.0;
        return true;
    }
    return false;
}

static bool smc_read_scaled_int(const char *keyName, double scale, double *outVal) {
    uint32_t type = 0, size = 0;
    uint8_t bytes[32] = {0};
    if (!smc_read_key(keyName, &type, &size, bytes)) return false;

    if (type == smc_fourcc("si16") && size == 2) {
        int16_t v = 0;
        memcpy(&v, bytes, 2);
        *outVal = (double)v * scale;
        return true;
    }
    if (type == smc_fourcc("ui16") && size == 2) {
        uint16_t v = 0;
        memcpy(&v, bytes, 2);
        *outVal = (double)v * scale;
        return true;
    }
    if (type == smc_fourcc("si32") && size == 4) {
        int32_t v = 0;
        memcpy(&v, bytes, 4);
        *outVal = (double)v * scale;
        return true;
    }
    if (type == smc_fourcc("ui32") && size == 4) {
        uint32_t v = 0;
        memcpy(&v, bytes, 4);
        *outVal = (double)v * scale;
        return true;
    }
    return false;
}

SMCPowerSample smc_read_power_sample(void) {
    SMCPowerSample s = {0};
    s.valid = smc_ensure_open();
    if (!s.valid) return s;

    s.hasDcInPower = smc_read_float_like("PDTR", &s.dcInPowerW);
    s.hasDcInVoltage = smc_read_float_like("VD0R", &s.dcInVoltageV);
    s.hasDcInCurrent = smc_read_float_like("ID0R", &s.dcInCurrentA);
    s.hasSystemPower = smc_read_float_like("PSTR", &s.systemPowerW);

    s.hasBatteryPower = smc_read_scaled_int("B0AP", 0.001, &s.batteryPowerW);
    s.hasBatteryVoltage = smc_read_scaled_int("B0AV", 0.001, &s.batteryVoltageV);
    s.hasBatteryCurrent = smc_read_scaled_int("B0AC", 0.001, &s.batteryCurrentA);
    s.hasBatteryTemp = smc_read_scaled_int("B0AT", 0.01, &s.batteryTempC);

    return s;
}
