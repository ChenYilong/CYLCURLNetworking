#import <Foundation/Foundation.h>

NS_ASSUME_NONNULL_BEGIN

/// Engine options. The same fields exist on every platform wrapper (Android, Flutter, React Native, HarmonyOS).
@interface CYLCronetOptions : NSObject
@property (nonatomic, assign) BOOL enableQuic;    // default YES
@property (nonatomic, assign) BOOL enableHttp2;   // default YES
@property (nonatomic, assign) BOOL enableBrotli;  // default YES
@property (nonatomic, copy, nullable) NSString *userAgent;
/// Host name to IP address, for example from HTTPDNS. TLS still uses the host name for SNI and certificate checks.
@property (nonatomic, copy) NSDictionary<NSString *, NSString *> *hostMappings;
@end

/// A finished response.
@interface CYLCronetResponse : NSObject
@property (nonatomic, copy, readonly) NSString *url;
@property (nonatomic, assign, readonly) NSInteger status;
@property (nonatomic, copy, readonly) NSDictionary<NSString *, NSString *> *headers;
@property (nonatomic, copy, readonly) NSData *body;
@end

typedef void (^CYLCronetCompletion)(CYLCronetResponse *_Nullable response, NSError *_Nullable error);

/// A small wrapper around Cronet (Chromium's network stack) with IP direct connection.
@interface CYLCronet : NSObject

/// Starts Cronet. Call once, on the main thread, before any request.
+ (void)startWithOptions:(CYLCronetOptions *)options NS_SWIFT_NAME(start(options:));

/// Replaces the host-to-IP mapping of the running engine (for example when HTTPDNS answers).
/// Uses Cronet's `+setHostResolverRulesForTesting:`, which exists in Cronet 107 and is not a stable API.
+ (void)setHostMappings:(NSDictionary<NSString *, NSString *> *)hostMappings NS_SWIFT_NAME(setHostMappings(_:));

/// A session configuration with Cronet installed, for apps that use NSURLSession directly
/// (for example CYLWebViewController's `sessionConfigurationHandler`). Call after `startWithOptions:`.
+ (void)installIntoSessionConfiguration:(NSURLSessionConfiguration *)configuration NS_SWIFT_NAME(install(into:));

/// Sends one request through Cronet. Redirects are followed. `completion` runs on a background queue.
+ (NSURLSessionDataTask *)requestWithURL:(NSString *)url
                                  method:(NSString *)method
                                 headers:(nullable NSDictionary<NSString *, NSString *> *)headers
                                    body:(nullable NSData *)body
                              completion:(CYLCronetCompletion)completion
    NS_SWIFT_NAME(request(url:method:headers:body:completion:));

/// `MAP host ip, MAP host ip` in Chromium's host mapping rule syntax, sorted by host. Nil for an invalid entry.
+ (nullable NSString *)hostResolverRulesForMappings:(NSDictionary<NSString *, NSString *> *)hostMappings
    NS_SWIFT_NAME(hostResolverRules(for:));

@end

NS_ASSUME_NONNULL_END
