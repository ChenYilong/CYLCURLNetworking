// Forwards NativeModules.CylCronet to CYLCronet (the CYLCURLNetworking Swift package).
#import <React/RCTBridgeModule.h>
@import CYLCronet;

@interface RNCylCronet : NSObject <RCTBridgeModule>
@end

@implementation RNCylCronet

RCT_EXPORT_MODULE(CylCronet)

+ (BOOL)requiresMainQueueSetup {
    return NO;
}

RCT_EXPORT_METHOD(start:(NSDictionary *)options
                  resolve:(RCTPromiseResolveBlock)resolve
                  reject:(RCTPromiseRejectBlock)reject) {
    CYLCronetOptions *o = [CYLCronetOptions new];
    o.enableQuic = [options[@"enableQuic"] boolValue];
    o.enableHttp2 = [options[@"enableHttp2"] boolValue];
    o.enableBrotli = [options[@"enableBrotli"] boolValue];
    id ua = options[@"userAgent"];
    o.userAgent = [ua isKindOfClass:NSString.class] ? ua : nil;
    o.hostMappings = options[@"hostMappings"] ?: @{};
    // Cronet must start on the main thread.
    dispatch_async(dispatch_get_main_queue(), ^{
        [CYLCronet startWithOptions:o];
        resolve(nil);
    });
}

RCT_EXPORT_METHOD(setHostMappings:(NSDictionary *)hostMappings
                  resolve:(RCTPromiseResolveBlock)resolve
                  reject:(RCTPromiseRejectBlock)reject) {
    [CYLCronet setHostMappings:hostMappings];
    resolve(nil);
}

RCT_EXPORT_METHOD(request:(NSString *)url
                  method:(NSString *)method
                  headers:(NSDictionary *)headers
                  bodyBase64:(nullable NSString *)bodyBase64
                  resolve:(RCTPromiseResolveBlock)resolve
                  reject:(RCTPromiseRejectBlock)reject) {
    NSData *body = bodyBase64 ? [[NSData alloc] initWithBase64EncodedString:bodyBase64 options:0] : nil;
    [CYLCronet requestWithURL:url method:method headers:headers body:body
                   completion:^(CYLCronetResponse *response, NSError *error) {
        if (!response) {
            reject(@"network", error.localizedDescription ?: @"request failed", error);
            return;
        }
        resolve(@{
            @"url": response.url,
            @"status": @(response.status),
            @"headers": response.headers,
            @"bodyBase64": [response.body base64EncodedStringWithOptions:0],
        });
    }];
}

@end
