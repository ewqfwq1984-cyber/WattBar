#ifndef SMCBridge_h
#define SMCBridge_h

#include <stdbool.h>

typedef struct {
    bool valid;
    double dcInPowerW;       // PDTR
    double dcInVoltageV;     // VD0R
    double dcInCurrentA;     // ID0R
    double systemPowerW;     // PSTR
    double batteryPowerW;    // B0AP (mW -> W, signed)
    double batteryVoltageV;  // B0AV (mV -> V)
    double batteryCurrentA;  // B0AC (mA -> A, signed)
    double batteryTempC;     // B0AT (0.01 C -> C)
    bool hasDcInPower;
    bool hasDcInVoltage;
    bool hasDcInCurrent;
    bool hasSystemPower;
    bool hasBatteryPower;
    bool hasBatteryVoltage;
    bool hasBatteryCurrent;
    bool hasBatteryTemp;
} SMCPowerSample;

SMCPowerSample smc_read_power_sample(void);

#endif
