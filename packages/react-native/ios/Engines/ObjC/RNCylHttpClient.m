// Registers the Swift module RNCylHttpClient as NativeModules.CylHttpClient. Built only when CYL_NETWORKING_ENGINES is set
// (see Package.swift); scripts/verify-react-native/run.sh calls it on an iOS simulator with both package traits.
#import <React/RCTBridgeModule.h>

@interface RCT_EXTERN_REMAP_MODULE (CylHttpClient, RNCylHttpClient, NSObject)

RCT_EXTERN_METHOD(newClient:(NSDictionary *)config
                  resolve:(RCTPromiseResolveBlock)resolve
                  reject:(RCTPromiseRejectBlock)reject)

RCT_EXTERN_METHOD(execute:(NSInteger)clientId
                  callId:(NSInteger)callId
                  url:(NSString *)url
                  method:(NSString *)method
                  headers:(NSArray *)headers
                  bodyBase64:(nullable NSString *)bodyBase64
                  resolve:(RCTPromiseResolveBlock)resolve
                  reject:(RCTPromiseRejectBlock)reject)

RCT_EXTERN_METHOD(cancel:(NSInteger)callId
                  resolve:(RCTPromiseResolveBlock)resolve
                  reject:(RCTPromiseRejectBlock)reject)

RCT_EXTERN_METHOD(closeClient:(NSInteger)clientId
                  resolve:(RCTPromiseResolveBlock)resolve
                  reject:(RCTPromiseRejectBlock)reject)

@end
