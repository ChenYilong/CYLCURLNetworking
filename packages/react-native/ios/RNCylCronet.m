// Registers the Swift module RNCylCronet as NativeModules.CylCronet. React Native needs these macros in Objective-C.
#import <React/RCTBridgeModule.h>

@interface RCT_EXTERN_REMAP_MODULE (CylCronet, RNCylCronet, NSObject)

RCT_EXTERN_METHOD(start:(NSDictionary *)options
                  resolve:(RCTPromiseResolveBlock)resolve
                  reject:(RCTPromiseRejectBlock)reject)

RCT_EXTERN_METHOD(setHostMappings:(NSDictionary *)hostMappings
                  resolve:(RCTPromiseResolveBlock)resolve
                  reject:(RCTPromiseRejectBlock)reject)

RCT_EXTERN_METHOD(request:(NSString *)url
                  method:(NSString *)method
                  headers:(NSDictionary *)headers
                  bodyBase64:(nullable NSString *)bodyBase64
                  resolve:(RCTPromiseResolveBlock)resolve
                  reject:(RCTPromiseRejectBlock)reject)

@end
