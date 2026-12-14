#import "CYLCronet.h"
@import Cronet;

@implementation CYLCronetOptions

- (instancetype)init {
    if ((self = [super init])) {
        _enableQuic = YES;
        _enableHttp2 = YES;
        _enableBrotli = YES;
        _hostMappings = @{};
    }
    return self;
}

@end

@interface CYLCronetResponse ()
@property (nonatomic, copy, readwrite) NSString *url;
@property (nonatomic, assign, readwrite) NSInteger status;
@property (nonatomic, copy, readwrite) NSDictionary<NSString *, NSString *> *headers;
@property (nonatomic, copy, readwrite) NSData *body;
@end

@implementation CYLCronetResponse
@end

static NSURLSession *CYLCronetSession;
static BOOL CYLCronetStarted;

@implementation CYLCronet

+ (void)startWithOptions:(CYLCronetOptions *)options {
    @synchronized(self) {
        if (CYLCronetStarted) {
            return;
        }
        [Cronet setQuicEnabled:options.enableQuic];
        [Cronet setHttp2Enabled:options.enableHttp2];
        [Cronet setBrotliEnabled:options.enableBrotli];
        if (options.userAgent.length > 0) {
            [Cronet setUserAgent:options.userAgent partial:NO];
        }
        NSString *rules = [self hostResolverRulesForMappings:options.hostMappings];
        if (rules.length > 0) {
            NSDictionary *experimental = @{ @"HostResolverRules": @{ @"host_resolver_rules": rules } };
            NSData *json = [NSJSONSerialization dataWithJSONObject:experimental options:0 error:nil];
            [Cronet setExperimentalOptions:[[NSString alloc] initWithData:json encoding:NSUTF8StringEncoding]];
        }
        [Cronet start];
        NSURLSessionConfiguration *configuration = [NSURLSessionConfiguration defaultSessionConfiguration];
        [Cronet installIntoSessionConfiguration:configuration];
        CYLCronetSession = [NSURLSession sessionWithConfiguration:configuration];
        CYLCronetStarted = YES;
    }
}

+ (void)setHostMappings:(NSDictionary<NSString *, NSString *> *)hostMappings {
    NSString *rules = [self hostResolverRulesForMappings:hostMappings];
    if (!rules) {
        return;
    }
    @synchronized(self) {
        if (CYLCronetStarted) {
            [Cronet setHostResolverRulesForTesting:rules];
        }
    }
}

+ (void)installIntoSessionConfiguration:(NSURLSessionConfiguration *)configuration {
    [Cronet installIntoSessionConfiguration:configuration];
}

+ (NSURLSessionDataTask *)requestWithURL:(NSString *)url
                                  method:(NSString *)method
                                 headers:(NSDictionary<NSString *, NSString *> *)headers
                                    body:(NSData *)body
                              completion:(CYLCronetCompletion)completion {
    NSURLSession *session;
    @synchronized(self) {
        session = CYLCronetSession;
    }
    NSAssert(session != nil, @"+[CYLCronet startWithOptions:] has not been called");
    NSMutableURLRequest *request = [NSMutableURLRequest requestWithURL:[NSURL URLWithString:url]];
    request.HTTPMethod = method.length > 0 ? method : @"GET";
    [headers enumerateKeysAndObjectsUsingBlock:^(NSString *name, NSString *value, BOOL *stop) {
        [request setValue:value forHTTPHeaderField:name];
    }];
    request.HTTPBody = body;
    NSURLSessionDataTask *task = [session dataTaskWithRequest:request
                                            completionHandler:^(NSData *data, NSURLResponse *response, NSError *error) {
        if (error) {
            completion(nil, error);
            return;
        }
        NSHTTPURLResponse *http = (NSHTTPURLResponse *)response;
        CYLCronetResponse *result = [CYLCronetResponse new];
        result.url = response.URL.absoluteString ?: url;
        result.status = [http isKindOfClass:[NSHTTPURLResponse class]] ? http.statusCode : 0;
        result.headers = [http isKindOfClass:[NSHTTPURLResponse class]] ? (NSDictionary *)http.allHeaderFields : @{};
        result.body = data ?: [NSData data];
        completion(result, nil);
    }];
    [task resume];
    return task;
}

+ (NSString *)hostResolverRulesForMappings:(NSDictionary<NSString *, NSString *> *)hostMappings {
    NSMutableCharacterSet *hostChars = [NSMutableCharacterSet alphanumericCharacterSet];
    [hostChars addCharactersInString:@".-*"];
    NSMutableCharacterSet *ipChars = [NSMutableCharacterSet alphanumericCharacterSet];
    [ipChars addCharactersInString:@".:[]"];
    NSMutableArray<NSString *> *rules = [NSMutableArray array];
    for (NSString *host in [hostMappings.allKeys sortedArrayUsingSelector:@selector(compare:)]) {
        NSString *ip = hostMappings[host];
        if (host.length == 0 || ip.length == 0
            || [host rangeOfCharacterFromSet:hostChars.invertedSet].location != NSNotFound
            || [ip rangeOfCharacterFromSet:ipChars.invertedSet].location != NSNotFound) {
            return nil;
        }
        // An IPv6 literal must be in brackets in a mapping rule.
        NSString *target = ([ip containsString:@":"] && ![ip hasPrefix:@"["]) ? [NSString stringWithFormat:@"[%@]", ip] : ip;
        [rules addObject:[NSString stringWithFormat:@"MAP %@ %@", host, target]];
    }
    return [rules componentsJoinedByString:@", "];
}

@end
