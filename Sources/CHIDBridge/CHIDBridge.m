// Adapted from the MIT-licensed exelban/Stats Apple Silicon sensor reader.
// Original copyright (c) 2019 Serhiy Mytrovtsiy.

#import "CHIDBridge.h"
#import <IOKit/hidsystem/IOHIDEventSystemClient.h>
#import <IOKit/hidsystem/IOHIDServiceClient.h>
#import <math.h>

typedef struct __IOHIDEvent *IOHIDEventRef;
typedef struct __IOHIDServiceClient *IOHIDServiceClientRef;
typedef double IOHIDFloat;

#define SB_IOHID_EVENT_FIELD_BASE(type) (type << 16)

extern IOHIDEventSystemClientRef IOHIDEventSystemClientCreate(CFAllocatorRef allocator);
extern int IOHIDEventSystemClientSetMatching(IOHIDEventSystemClientRef client, CFDictionaryRef match);
extern IOHIDEventRef IOHIDServiceClientCopyEvent(IOHIDServiceClientRef service, int64_t type, int32_t options, int64_t timestamp);
extern CFTypeRef IOHIDServiceClientCopyProperty(IOHIDServiceClientRef service, CFStringRef property);
extern IOHIDFloat IOHIDEventGetFloatValue(IOHIDEventRef event, int32_t field);

static NSMutableDictionary<NSString *, NSArray *> *SBServiceCache(void) {
    static NSMutableDictionary<NSString *, NSArray *> *cache;
    static dispatch_once_t onceToken;
    dispatch_once(&onceToken, ^{ cache = [NSMutableDictionary dictionary]; });
    return cache;
}

static NSMutableDictionary<NSString *, NSValue *> *SBClientCache(void) {
    static NSMutableDictionary<NSString *, NSValue *> *cache;
    static dispatch_once_t onceToken;
    dispatch_once(&onceToken, ^{ cache = [NSMutableDictionary dictionary]; });
    return cache;
}

static BOOL SBIsSaneReading(int32_t type, double value) {
    if (!isfinite(value)) return NO;
    if (type == 15) {
        // Temperature in Celsius.
        return value > 0.0 && value < 130.0;
    }
    // Voltage / Current rails in event type 25.
    return fabs(value) > 0.001 && fabs(value) < 300.0;
}

void SBResetHIDCache(void) {
    NSMutableDictionary *serviceCache = SBServiceCache();
    NSMutableDictionary *clientCache = SBClientCache();
    @synchronized (serviceCache) {
        [serviceCache removeAllObjects];
        for (NSValue *wrapped in clientCache.allValues) {
            IOHIDEventSystemClientRef client = (IOHIDEventSystemClientRef)wrapped.pointerValue;
            if (client) CFRelease(client);
        }
        [clientCache removeAllObjects];
    }
}

static NSArray * _Nullable SBDiscoverServices(int32_t page, int32_t usage, BOOL forceRefresh) {
    NSMutableDictionary *serviceCache = SBServiceCache();
    NSMutableDictionary *clientCache = SBClientCache();
    NSString *cacheKey = [NSString stringWithFormat:@"%d:%d", page, usage];
    @synchronized (serviceCache) {
        if (forceRefresh) {
            [serviceCache removeObjectForKey:cacheKey];
            NSValue *oldWrapped = clientCache[cacheKey];
            if (oldWrapped) {
                IOHIDEventSystemClientRef oldClient = (IOHIDEventSystemClientRef)oldWrapped.pointerValue;
                if (oldClient) CFRelease(oldClient);
                [clientCache removeObjectForKey:cacheKey];
            }
        }
        NSArray *cached = serviceCache[cacheKey];
        if (cached) return cached;

        IOHIDEventSystemClientRef client = IOHIDEventSystemClientCreate(kCFAllocatorDefault);
        if (!client) return nil;
        NSDictionary *matching = @{ @"PrimaryUsagePage": @(page), @"PrimaryUsage": @(usage) };
        IOHIDEventSystemClientSetMatching(client, (__bridge CFDictionaryRef)matching);
        CFArrayRef discovered = IOHIDEventSystemClientCopyServices(client);
        if (!discovered) {
            CFRelease(client);
            return nil;
        }
        cached = CFBridgingRelease(discovered);
        serviceCache[cacheKey] = cached;
        // IOHIDServiceClient objects depend on their event-system client.
        clientCache[cacheKey] = [NSValue valueWithPointer:client];
        return cached;
    }
}

static NSDictionary<NSString *, NSNumber *> *SBReadServices(NSArray *cachedServices, int32_t type, NSInteger *outEvents) {
    CFArrayRef services = (__bridge CFArrayRef)cachedServices;
    NSMutableDictionary<NSString *, NSNumber *> *result = [NSMutableDictionary dictionary];
    NSInteger eventCount = 0;

    for (CFIndex index = 0; index < CFArrayGetCount(services); index++) {
        IOHIDServiceClientRef service = (IOHIDServiceClientRef)CFArrayGetValueAtIndex(services, index);
        CFTypeRef property = IOHIDServiceClientCopyProperty(service, CFSTR("Product"));
        NSString *name = property ? CFBridgingRelease(property) : nil;
        IOHIDEventRef event = IOHIDServiceClientCopyEvent(service, type, 0, 0);
        if (!event) continue;
        eventCount++;
        double value = IOHIDEventGetFloatValue(event, SB_IOHID_EVENT_FIELD_BASE(type));
        CFRelease(event);
        if (!name || !isfinite(value)) continue;

        NSNumber *existing = result[name];
        if (!existing) {
            result[name] = @(value);
            continue;
        }
        double prev = existing.doubleValue;
        BOOL prevSane = SBIsSaneReading(type, prev);
        BOOL curSane = SBIsSaneReading(type, value);
        if (curSane && !prevSane) {
            result[name] = @(value);
        } else if (curSane && prevSane) {
            if (type == 15) {
                // Keep the hottest reading among identically named die sensors.
                if (value > prev) result[name] = @(value);
            } else {
                if (fabs(value) > fabs(prev)) result[name] = @(value);
            }
        }
    }
    if (outEvents) *outEvents = eventCount;
    return result;
}

NSDictionary<NSString *, NSNumber *> *SBAppleSiliconSensors(int32_t page, int32_t usage, int32_t type) {
    NSArray *services = SBDiscoverServices(page, usage, NO);
    if (!services) return nil;

    NSInteger events = 0;
    NSDictionary<NSString *, NSNumber *> *result = SBReadServices(services, type, &events);

    // If cached services stopped returning events (e.g. after sleep/wake), refresh once.
    if (events == 0 && services.count > 0) {
        NSArray *refreshed = SBDiscoverServices(page, usage, YES);
        if (refreshed) {
            result = SBReadServices(refreshed, type, &events);
        }
    }
    return result;
}

NSDictionary<NSString *, NSNumber *> *SBHIDDiagnostics(int32_t page, int32_t usage, int32_t type) {
    IOHIDEventSystemClientRef client = IOHIDEventSystemClientCreate(kCFAllocatorDefault);
    if (!client) return @{ @"client": @0 };
    NSDictionary *matchingDictionary = @{ @"PrimaryUsagePage": @(page), @"PrimaryUsage": @(usage) };
    IOHIDEventSystemClientSetMatching(client, (__bridge CFDictionaryRef)matchingDictionary);
    CFArrayRef services = IOHIDEventSystemClientCopyServices(client);
    if (!services) { CFRelease(client); return @{ @"client": @1, @"services": @0 }; }
    NSInteger matching = 0, names = 0, events = 0;
    for (CFIndex index = 0; index < CFArrayGetCount(services); index++) {
        IOHIDServiceClientRef service = (IOHIDServiceClientRef)CFArrayGetValueAtIndex(services, index);
        matching++;
        CFTypeRef name = IOHIDServiceClientCopyProperty(service, CFSTR("Product"));
        if (name) { names++; CFRelease(name); }
        IOHIDEventRef event = IOHIDServiceClientCopyEvent(service, type, 0, 0);
        if (event) { events++; CFRelease(event); }
    }
    NSDictionary *result = @{ @"client": @1, @"services": @(CFArrayGetCount(services)), @"matching": @(matching), @"names": @(names), @"events": @(events) };
    CFRelease(services);
    CFRelease(client);
    return result;
}
