#import <Foundation/Foundation.h>

NS_ASSUME_NONNULL_BEGIN

/// Reads Apple Silicon telemetry published through the HID event system.
/// When multiple HID services share the same Product label, keeps the highest
/// valid reading so hot die sensors are never overwritten by cooler siblings.
NSDictionary<NSString *, NSNumber *> * _Nullable SBAppleSiliconSensors(
    int32_t usagePage,
    int32_t usage,
    int32_t eventType
);

/// Clears cached HID clients/services (for example after wake from sleep).
void SBResetHIDCache(void);

NSDictionary<NSString *, NSNumber *> *SBHIDDiagnostics(int32_t usagePage, int32_t usage, int32_t eventType);

NS_ASSUME_NONNULL_END
