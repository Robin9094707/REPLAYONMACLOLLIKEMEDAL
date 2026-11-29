#import <Foundation/Foundation.h>

NS_ASSUME_NONNULL_BEGIN

/// Runtime-only access to the macOS Sidecar service. No linkage to a private framework.
@interface SXSidecar : NSObject
+ (BOOL)isAvailable;
+ (NSArray<NSString *> *)deviceNames;
+ (NSArray<NSString *> *)connectedDeviceNames;
+ (BOOL)connectToDeviceNamed:(NSString *)name completion:(void (^)(NSError * _Nullable error))completion
    NS_SWIFT_NAME(connect(to:completion:));
@end

NS_ASSUME_NONNULL_END
