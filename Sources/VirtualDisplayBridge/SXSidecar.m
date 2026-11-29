#import "SXSidecar.h"
#import <dlfcn.h>
#import <dispatch/dispatch.h>

@protocol SXSidecarDevice <NSObject>
- (NSString *)name;
- (NSString *)model;
@end

@protocol SXSidecarDevices <NSObject>
+ (id)allDevices;
@end

@protocol SXSidecarManager <NSObject>
+ (id)sharedManager;
- (id)devices;
- (id)connectedDevices;
- (void)connectToDevice:(id)device completion:(void (^)(NSError *))completion;
@end

static id<SXSidecarManager> SXManager(void) {
    static dispatch_once_t once;
    dispatch_once(&once, ^{
        dlopen("/System/Library/PrivateFrameworks/SidecarCore.framework/SidecarCore", RTLD_LAZY | RTLD_LOCAL);
    });
    Class<SXSidecarManager> cls = (Class<SXSidecarManager>)NSClassFromString(@"SidecarDisplayManager");
    return [cls respondsToSelector:@selector(sharedManager)] ? [cls sharedManager] : nil;
}

static NSArray *SXDeviceArray(id collection) {
    if ([collection isKindOfClass:NSArray.class]) { return collection; }
    if ([collection isKindOfClass:NSSet.class]) { return [collection allObjects]; }
    if ([collection isKindOfClass:NSOrderedSet.class]) { return [collection array]; }
    return @[];
}

static BOOL SXIsTablet(id<SXSidecarDevice> device) {
    if (![device respondsToSelector:@selector(name)]) { return NO; }
    id name = [device name];
    if (![name isKindOfClass:NSString.class] || [name length] == 0) { return NO; }
    if (![device respondsToSelector:@selector(model)]) { return YES; }
    id model = [device model];
    return ![model isKindOfClass:NSString.class] || [model length] == 0 || [model hasPrefix:@"iPad"];
}

static NSArray *SXManagerDevices(id<SXSidecarManager> manager) {
    return [manager respondsToSelector:@selector(devices)] ? SXDeviceArray([manager devices]) : @[];
}

static NSArray *SXCatalogueDevices(void) {
    Class<SXSidecarDevices> cls = (Class<SXSidecarDevices>)NSClassFromString(@"SidecarDevice");
    if (![cls respondsToSelector:@selector(allDevices)]) { return @[]; }
    NSMutableArray *devices = [NSMutableArray array];
    for (id<SXSidecarDevice> device in SXDeviceArray([cls allDevices])) {
        if ([device respondsToSelector:@selector(model)] && SXIsTablet(device)) { [devices addObject:device]; }
    }
    return devices;
}

static NSArray *SXMatches(NSArray *devices, NSString *name) {
    NSMutableOrderedSet *matches = [NSMutableOrderedSet orderedSet];
    for (id<SXSidecarDevice> device in devices) {
        if (SXIsTablet(device) && [[device name] caseInsensitiveCompare:name] == NSOrderedSame) {
            [matches addObject:device];
        }
    }
    return [matches array];
}

static NSArray<NSString *> *SXNames(NSArray *devices) {
    NSMutableSet<NSString *> *names = [NSMutableSet set];
    for (id<SXSidecarDevice> device in devices) {
        if (SXIsTablet(device)) { [names addObject:[device name]]; }
    }
    return [[names allObjects] sortedArrayUsingSelector:@selector(localizedStandardCompare:)];
}

@implementation SXSidecar

+ (BOOL)isAvailable {
    @try { return [SXManager() respondsToSelector:@selector(connectToDevice:completion:)]; }
    @catch (NSException *exception) { return NO; }
}

+ (NSArray<NSString *> *)deviceNames {
    @try { return SXNames([SXManagerDevices(SXManager()) arrayByAddingObjectsFromArray:SXCatalogueDevices()]); }
    @catch (NSException *exception) { return @[]; }
}

+ (NSArray<NSString *> *)connectedDeviceNames {
    @try {
        id<SXSidecarManager> manager = SXManager();
        return [manager respondsToSelector:@selector(connectedDevices)] ? SXNames(SXDeviceArray([manager connectedDevices])) : @[];
    } @catch (NSException *exception) {
        return @[];
    }
}

+ (BOOL)connectToDeviceNamed:(NSString *)name completion:(void (^)(NSError *))completion {
    @try {
        id<SXSidecarManager> manager = SXManager();
        if (![manager respondsToSelector:@selector(connectToDevice:completion:)]) { return NO; }

        NSArray *matches = SXMatches(SXManagerDevices(manager), name);
        if (matches.count == 0) { matches = SXMatches(SXCatalogueDevices(), name); }
        if (matches.count != 1) { return NO; }
        [manager connectToDevice:matches.firstObject completion:completion];
        return YES;
    } @catch (NSException *exception) {
        return NO;
    }
}
@end
